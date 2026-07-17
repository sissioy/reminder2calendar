import EventKit
import Foundation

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

@MainActor
final class EventKitClient {
    private let store = EKEventStore()
    private let calendarName: String

    init(calendarName: String) {
        self.calendarName = calendarName
    }

    func requestAccess() async throws {
        let remindersGranted = await requestRemindersAccess()
        let eventsGranted = await requestEventsAccess()

        if !remindersGranted || !eventsGranted {
            log("Bundle identifier: \(Bundle.main.bundleIdentifier ?? "none")")
            log("Reminders access status: \(accessStatusText(EKEventStore.authorizationStatus(for: .reminder)))")
            log("Calendar access status: \(accessStatusText(EKEventStore.authorizationStatus(for: .event)))")
            throw SyncError.accessDenied
        }
    }

    func changeNotifications() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let token = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged,
                object: store,
                queue: .main
            ) { _ in
                continuation.yield(())
            }

            continuation.onTermination = { _ in
                NotificationCenter.default.removeObserver(token)
            }
        }
    }

    func reminderLists() -> [EKCalendar] {
        store.calendars(for: .reminder)
    }

    func eventCalendars() -> [EKCalendar] {
        store.calendars(for: .event)
    }

    func targetReminderList(named name: String) -> EKCalendar? {
        reminderLists().first { $0.title == name }
    }

    func fetchReminders(in reminderList: EKCalendar) async -> [ReminderSnapshot] {
        let predicate = store.predicateForReminders(in: [reminderList])

        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let snapshots = (reminders ?? []).map {
                    ReminderSnapshot(
                        id: $0.calendarItemIdentifier,
                        title: $0.title ?? "",
                        notes: $0.notes ?? "",
                        isCompleted: $0.isCompleted,
                        completedAt: $0.completionDate
                    )
                }
                continuation.resume(returning: snapshots)
            }
        }
    }

    func createCalendarEvent(_ draft: CalendarEventDraft) throws {
        try createCalendarEvent(
            title: draft.title,
            startAt: draft.startAt,
            endAt: draft.endAt,
            notes: draft.notes
        )
    }

    func createCalendarEvent(
        title: String,
        startAt: Date,
        endAt: Date,
        notes: String
    ) throws {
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
        if let calendar = eventCalendars().first(where: { $0.title == calendarName }) {
            return calendar
        }

        guard let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
            ?? store.sources.first
        else {
            throw SyncError.noCalendarSource
        }

        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = calendarName
        calendar.source = source

        try store.saveCalendar(calendar, commit: true)
        return calendar
    }

    private func requestRemindersAccess() async -> Bool {
        if #available(macOS 14.0, *) {
            do {
                return try await store.requestFullAccessToReminders()
            } catch {
                log("Reminders access failed: \(error)")
                return false
            }
        }

        return await requestLegacyAccess(to: .reminder, name: "Reminders")
    }

    private func requestEventsAccess() async -> Bool {
        if #available(macOS 14.0, *) {
            do {
                return try await store.requestFullAccessToEvents()
            } catch {
                log("Calendar access failed: \(error)")
                return false
            }
        }

        return await requestLegacyAccess(to: .event, name: "Calendar")
    }

    private func requestLegacyAccess(to entityType: EKEntityType, name: String) async -> Bool {
        await withCheckedContinuation { continuation in
            store.requestAccess(to: entityType) { granted, error in
                if let error {
                    log("\(name) access failed: \(error)")
                }
                continuation.resume(returning: granted)
            }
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
