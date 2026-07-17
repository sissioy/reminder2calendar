import Foundation

@MainActor
final class ReminderCalendarSync {
    private let config: Config
    private let client: EventKitClient
    private var state: SyncState
    private var hasBaseline = false
    private var missingListLogged = false
    private var debounceTask: Task<Void, Never>?
    private var isSyncing = false
    private var syncRequested = false

    init(config: Config, startedAt: Date = Date()) {
        self.config = config
        self.client = EventKitClient(calendarName: config.calendarName)
        self.state = SyncState(
            startedAt: startedAt,
            durationMinutes: config.durationMinutes
        )
    }

    func start() async throws {
        try await client.requestAccess()
        let changes = client.changeNotifications()

        await syncOnce()

        log("Reminder Calendar Sync started. Watching Reminders list: \(config.reminderListName)")
        log("Watching \(state.watchedOpenIds.count) open reminders. Completed reminders before startup are ignored.")

        for await _ in changes {
            scheduleSync()
        }
    }

    func diagnose() async throws {
        try await client.requestAccess()

        log("Diagnose: target Reminders list = \(config.reminderListName)")
        log("Diagnose: target Calendar = \(config.calendarName)")

        let reminderLists = client.reminderLists()
        var foundTargetList = false

        for reminderList in reminderLists where reminderList.title == config.reminderListName {
            foundTargetList = true
            let reminders = await client.fetchReminders(in: reminderList)
            let completedCount = reminders.filter(\.isCompleted).count
            let openCount = reminders.count - completedCount

            for reminder in reminders.prefix(5) {
                log("Diagnose: sample reminder title = \(reminder.title)")
            }

            log("Diagnose: found target list. raw=\(reminders.count), open=\(openCount), completed=\(completedCount)")
        }

        log("Diagnose: Reminders lists = \(reminderLists.map(\.title).joined(separator: ", "))")

        if !foundTargetList {
            log("Diagnose: target Reminders list NOT found")
        }

        let eventCalendars = client.eventCalendars()
        let foundTargetCalendar = eventCalendars.contains { $0.title == config.calendarName }
        log("Diagnose: Calendars = \(eventCalendars.map(\.title).joined(separator: ", "))")

        if foundTargetCalendar {
            log("Diagnose: found target Calendar")
        } else {
            log("Diagnose: target Calendar not found yet. It will be created on first sync.")
        }
    }

    func testCalendarCreate() async throws {
        try await client.requestAccess()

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
        try client.createCalendarEvent(
            title: title,
            startAt: startAt,
            endAt: endAt,
            notes: ""
        )
        log("Test Calendar: created event '\(title)' at \(startAt)")
    }

    private func scheduleSync() {
        if isSyncing {
            syncRequested = true
            return
        }

        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 1_000_000_000)
            } catch {
                return
            }

            await self?.runScheduledSync()
        }
    }

    private func runScheduledSync() async {
        guard !Task.isCancelled else {
            return
        }

        isSyncing = true
        defer {
            isSyncing = false
            debounceTask = nil
        }

        while true {
            syncRequested = false
            await syncOnce()

            guard syncRequested else {
                return
            }

            do {
                try await Task.sleep(nanoseconds: 1_000_000_000)
            } catch {
                return
            }
        }
    }

    private func syncOnce() async {
        guard let reminderList = client.targetReminderList(named: config.reminderListName) else {
            if !missingListLogged {
                log("Reminders list not found: \(config.reminderListName)")
                missingListLogged = true
            }
            return
        }

        missingListLogged = false

        let reminders = await client.fetchReminders(in: reminderList)
        if !hasBaseline {
            state.initialize(with: reminders)
            hasBaseline = true
        }

        let detectedAt = Date()
        for draft in state.eventCandidates(from: reminders, detectedAt: detectedAt) {
            do {
                log("Detected completed reminder: \(draft.title) at \(draft.endAt)")
                try client.createCalendarEvent(draft)
                state.markSynced(reminderId: draft.reminderId)
                log("Created calendar event for completed reminder: \(draft.title)")
            } catch {
                log("Calendar create failed for reminder '\(draft.title)': \(error)")
            }
        }
    }
}
