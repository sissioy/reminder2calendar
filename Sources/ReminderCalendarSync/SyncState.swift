import Foundation

struct ReminderSnapshot: Equatable, Sendable {
    let id: String
    let title: String
    let notes: String
    let isCompleted: Bool
    let completedAt: Date?
}

struct CalendarEventDraft: Equatable, Sendable {
    let reminderId: String
    let title: String
    let notes: String
    let startAt: Date
    let endAt: Date
}

struct SyncState {
    let startedAt: Date
    let durationMinutes: Int

    private(set) var watchedOpenIds = Set<String>()
    private var seenIds = Set<String>()
    private var eligibleCompletedIds = Set<String>()
    private var syncedCompletedIds = Set<String>()

    init(startedAt: Date, durationMinutes: Int) {
        self.startedAt = startedAt
        self.durationMinutes = durationMinutes
    }

    mutating func initialize(with reminders: [ReminderSnapshot]) {
        seenIds = Set(reminders.map(\.id))
        watchedOpenIds = Set(reminders.filter { !$0.isCompleted }.map(\.id))
        eligibleCompletedIds.removeAll()
        syncedCompletedIds.removeAll()
    }

    mutating func eventCandidates(
        from reminders: [ReminderSnapshot],
        detectedAt: Date
    ) -> [CalendarEventDraft] {
        var candidates = [CalendarEventDraft]()
        let currentIds = Set(reminders.map(\.id))

        for reminder in reminders {
            if !reminder.isCompleted {
                seenIds.insert(reminder.id)
                watchedOpenIds.insert(reminder.id)
                eligibleCompletedIds.remove(reminder.id)
                continue
            }

            let wasWatchedOpen = watchedOpenIds.contains(reminder.id)
            let isNewlySeenWithoutDate = !seenIds.contains(reminder.id) && reminder.completedAt == nil
            let completedAfterStart = reminder.completedAt.map { $0 >= startedAt } ?? false

            if wasWatchedOpen || completedAfterStart || isNewlySeenWithoutDate {
                eligibleCompletedIds.insert(reminder.id)
            }

            if eligibleCompletedIds.contains(reminder.id)
                && !syncedCompletedIds.contains(reminder.id) {
                let endAt = reminder.completedAt ?? detectedAt
                let startAt = endAt.addingTimeInterval(TimeInterval(-durationMinutes * 60))

                candidates.append(
                    CalendarEventDraft(
                        reminderId: reminder.id,
                        title: reminder.title,
                        notes: reminder.notes,
                        startAt: startAt,
                        endAt: endAt
                    )
                )
            }

            seenIds.insert(reminder.id)
        }

        watchedOpenIds.formIntersection(currentIds)
        return candidates
    }

    mutating func markSynced(reminderId: String) {
        syncedCompletedIds.insert(reminderId)
        eligibleCompletedIds.remove(reminderId)
        watchedOpenIds.remove(reminderId)
    }
}
