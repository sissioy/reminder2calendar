import EventKit
import Foundation

struct Config {
    var calendarName = "Target Calendar"
    var reminderListName = "Target Reminder List"
    var durationMinutes = 30

    static func load(from directory: URL) -> Config {
        var config = Config()
        let path = directory.appendingPathComponent("config.txt").path

        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            log("No config.txt found. Using defaults.")
            return config
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }

            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count != 2 {
                continue
            }

            let key = String(parts[0])
            let value = String(parts[1])

            if key == "calendarName" {
                config.calendarName = value
            } else if key == "reminderListName" {
                config.reminderListName = value
            } else if key == "durationMinutes" {
                config.durationMinutes = Int(value) ?? config.durationMinutes
            }
        }

        return config
    }
}

enum SyncError: Error, CustomStringConvertible {
    case accessDenied
    case noCalendarSource

    var description: String {
        switch self {
        case .accessDenied:
            return "Reminders and Calendar access are required"
        case .noCalendarSource:
            return "No writable Calendar source is available"
        }
    }
}

final class ReminderCalendarSync {
    private let config: Config
    private let store = EKEventStore()
    private let startedAt = Date()
    private var watchedOpenIds = Set<String>()
    private var syncedCompletedIds = Set<String>()
    private var missingListLogged = false
    private var pendingSync: DispatchWorkItem?

    init(config: Config) {
        self.config = config
    }

    func start() throws {
        try requestAccess()
        initializeWatchedOpenIds()

        log("Reminder Calendar Sync started. Watching Reminders list: \(config.reminderListName)")
        log("Watching \(watchedOpenIds.count) open reminders. Completed reminders before startup are ignored.")

        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleSync()
        }

        RunLoop.main.run()
    }

    func diagnose() throws {
        try requestAccess()

        log("Diagnose: target Reminders list = \(config.reminderListName)")
        log("Diagnose: target Calendar = \(config.calendarName)")

        let reminderLists = store.calendars(for: .reminder)
        var foundTargetList = false

        for reminderList in reminderLists {
            if reminderList.title == config.reminderListName {
                foundTargetList = true
                let reminders = fetchReminders(in: reminderList)
                let completedCount = reminders.filter { $0.isCompleted }.count
                let openCount = reminders.count - completedCount

                for reminder in reminders.prefix(5) {
                    log("Diagnose: sample reminder title = \(reminder.title ?? "")")
                }

                log("Diagnose: found target list. raw=\(reminders.count), open=\(openCount), completed=\(completedCount)")
            }
        }

        log("Diagnose: Reminders lists = \(reminderLists.map(\.title).joined(separator: ", "))")

        if !foundTargetList {
            log("Diagnose: target Reminders list NOT found")
        }

        let eventCalendars = store.calendars(for: .event)
        let foundTargetCalendar = eventCalendars.contains { $0.title == config.calendarName }
        log("Diagnose: Calendars = \(eventCalendars.map(\.title).joined(separator: ", "))")

        if foundTargetCalendar {
            log("Diagnose: found target Calendar")
        } else {
            log("Diagnose: target Calendar not found yet. It will be created on first sync.")
        }
    }

    func testCalendarCreate() throws {
        try requestAccess()

        let components = DateComponents(
            calendar: Calendar.current,
            timeZone: TimeZone.current,
            year: 2026,
            month: 5,
            day: 11,
            hour: 12
        )
        let startAt = components.date!
        let endAt = startAt.addingTimeInterval(30 * 60)
        let title = "Reminder Calendar Sync Test"

        log("Test Calendar: creating event in \(config.calendarName)")
        try createCalendarEvent(title: title, startAt: startAt, endAt: endAt, notes: "")
        log("Test Calendar: created event '\(title)' at \(startAt)")
    }

    private func scheduleSync() {
        pendingSync?.cancel()

        let work = DispatchWorkItem { [weak self] in
            self?.syncNewlyCompletedReminders()
        }

        pendingSync = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func initializeWatchedOpenIds() {
        guard let reminderList = targetReminderList() else {
            log("Reminders list not found: \(config.reminderListName)")
            missingListLogged = true
            return
        }

        let reminders = fetchReminders(in: reminderList)
        watchedOpenIds = Set(reminders.filter { !$0.isCompleted }.map(\.calendarItemIdentifier))
    }

    private func syncNewlyCompletedReminders() {
        guard let reminderList = targetReminderList() else {
            if !missingListLogged {
                log("Reminders list not found: \(config.reminderListName)")
                missingListLogged = true
            }
            return
        }

        missingListLogged = false

        for reminder in fetchReminders(in: reminderList) {
            let reminderId = reminder.calendarItemIdentifier

            if !reminder.isCompleted {
                watchedOpenIds.insert(reminderId)
                continue
            }

            guard let completedAt = reminder.completionDate else {
                continue
            }

            if !syncedCompletedIds.contains(reminderId)
                && (watchedOpenIds.contains(reminderId) || completedAt >= startedAt) {
                let title = reminder.title ?? ""
                let notes = reminder.notes ?? ""

                do {
                    log("Detected completed reminder: \(title) at \(completedAt)")
                    try syncReminder(title: title, notes: notes, completedAt: completedAt)
                    watchedOpenIds.remove(reminderId)
                    syncedCompletedIds.insert(reminderId)
                } catch {
                    log("Calendar create failed for reminder '\(title)': \(error)")
                }
            }
        }
    }

    private func syncReminder(title: String, notes: String, completedAt: Date) throws {
        let endAt = completedAt
        let startAt = completedAt.addingTimeInterval(TimeInterval(-config.durationMinutes * 60))

        try createCalendarEvent(title: title, startAt: startAt, endAt: endAt, notes: notes)
        log("Created calendar event for completed reminder: \(title)")
    }

    private func createCalendarEvent(title: String, startAt: Date, endAt: Date, notes: String) throws {
        let calendar = try getOrCreateCalendar()
        let event = EKEvent(eventStore: store)

        event.calendar = calendar
        event.title = title
        event.startDate = startAt
        event.endDate = endAt
        event.notes = notes

        try store.save(event, span: .thisEvent, commit: true)
    }

    private func getOrCreateCalendar() throws -> EKCalendar {
        if let calendar = store.calendars(for: .event).first(where: { $0.title == config.calendarName }) {
            return calendar
        }

        guard let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
            ?? store.sources.first
        else {
            throw SyncError.noCalendarSource
        }

        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = config.calendarName
        calendar.source = source

        try store.saveCalendar(calendar, commit: true)
        return calendar
    }

    private func targetReminderList() -> EKCalendar? {
        return store.calendars(for: .reminder).first { $0.title == config.reminderListName }
    }

    private func fetchReminders(in reminderList: EKCalendar) -> [EKReminder] {
        let predicate = store.predicateForReminders(in: [reminderList])
        var reminders = [EKReminder]()
        var done = false

        store.fetchReminders(matching: predicate) {
            reminders = $0 ?? []
            done = true
        }

        while !done {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        }

        return reminders
    }

    private func requestAccess() throws {
        var remindersGranted = false
        var eventsGranted = false
        var remindersDone = false
        var eventsDone = false

        if #available(macOS 14.0, *) {
            store.requestFullAccessToReminders { granted, error in
                if let error {
                    log("Reminders access failed: \(error)")
                }
                remindersGranted = granted
                remindersDone = true
            }

            while !remindersDone {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
            }

            store.requestFullAccessToEvents { granted, error in
                if let error {
                    log("Calendar access failed: \(error)")
                }
                eventsGranted = granted
                eventsDone = true
            }
        } else {
            store.requestAccess(to: .reminder) { granted, error in
                if let error {
                    log("Reminders access failed: \(error)")
                }
                remindersGranted = granted
                remindersDone = true
            }

            while !remindersDone {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
            }

            store.requestAccess(to: .event) { granted, error in
                if let error {
                    log("Calendar access failed: \(error)")
                }
                eventsGranted = granted
                eventsDone = true
            }
        }

        while !eventsDone {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
        }

        if !remindersGranted || !eventsGranted {
            log("Bundle identifier: \(Bundle.main.bundleIdentifier ?? "none")")
            log("Reminders access status: \(accessStatusText(EKEventStore.authorizationStatus(for: .reminder)))")
            log("Calendar access status: \(accessStatusText(EKEventStore.authorizationStatus(for: .event)))")
            throw SyncError.accessDenied
        }
    }

    private func accessStatusText(_ status: EKAuthorizationStatus) -> String {
        switch status {
        case .notDetermined:
            return "notDetermined"
        case .restricted:
            return "restricted"
        case .denied:
            return "denied"
        case .authorized:
            return "authorized"
        case .writeOnly:
            return "writeOnly"
        case .fullAccess:
            return "fullAccess"
        @unknown default:
            return "unknown"
        }
    }
}

func log(_ message: String) {
    print(message)
    fflush(stdout)
}

func executableDirectory() -> URL {
    let path = CommandLine.arguments[0]
    let executable: URL

    if path.hasPrefix("/") {
        executable = URL(fileURLWithPath: path)
    } else {
        executable = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(path)
    }

    return executable.standardizedFileURL.deletingLastPathComponent()
}

let config = Config.load(from: executableDirectory())
let sync = ReminderCalendarSync(config: config)
let command = CommandLine.arguments.dropFirst().first

do {
    if command == "diagnose" {
        try sync.diagnose()
    } else if command == "test-calendar" {
        try sync.testCalendarCreate()
    } else {
        try sync.start()
    }
} catch {
    log("Error: \(error)")
    exit(1)
}
