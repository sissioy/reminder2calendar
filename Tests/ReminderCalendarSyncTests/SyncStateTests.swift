import Foundation
import Testing
@testable import ReminderCalendarSync

@Suite
struct SyncStateTests {
    private let startedAt = Date(timeIntervalSince1970: 1_000)

    @Test
    func initializationIgnoresHistoricalCompletedReminder() {
        var state = SyncState(startedAt: startedAt, durationMinutes: 30)
        let reminder = snapshot(id: "old", completedAt: startedAt.addingTimeInterval(-1))

        state.initialize(with: [reminder])
        let candidates = state.eventCandidates(from: [reminder], detectedAt: startedAt)

        #expect(candidates.isEmpty)
    }

    @Test
    func openReminderCreatesOneEventAfterCompletion() {
        var state = SyncState(startedAt: startedAt, durationMinutes: 30)
        let open = snapshot(id: "work", isCompleted: false)
        let completedAt = startedAt.addingTimeInterval(60)
        let completed = snapshot(id: "work", completedAt: completedAt)

        state.initialize(with: [open])
        let candidates = state.eventCandidates(from: [completed], detectedAt: completedAt)

        #expect(candidates.count == 1)
        #expect(candidates[0].endAt == completedAt)
        #expect(candidates[0].startAt == completedAt.addingTimeInterval(-30 * 60))

        state.markSynced(reminderId: "work")
        #expect(state.eventCandidates(from: [completed], detectedAt: completedAt).isEmpty)
    }

    @Test
    func newCrossDeviceCompletionWithoutDateUsesDetectionTime() {
        var state = SyncState(startedAt: startedAt, durationMinutes: 30)
        let detectedAt = startedAt.addingTimeInterval(90)
        let completed = snapshot(id: "remote", completedAt: nil)

        state.initialize(with: [])
        let candidates = state.eventCandidates(from: [completed], detectedAt: detectedAt)

        #expect(candidates.count == 1)
        #expect(candidates[0].endAt == detectedAt)
    }

    @Test
    func baselineCompletionWithoutDateIsIgnored() {
        var state = SyncState(startedAt: startedAt, durationMinutes: 30)
        let completed = snapshot(id: "historical-remote", completedAt: nil)

        state.initialize(with: [completed])

        #expect(state.eventCandidates(from: [completed], detectedAt: startedAt).isEmpty)
    }

    @Test
    func failedWriteRemainsEligibleForRetry() {
        var state = SyncState(startedAt: startedAt, durationMinutes: 30)
        let open = snapshot(id: "retry", isCompleted: false)
        let completed = snapshot(id: "retry", completedAt: startedAt.addingTimeInterval(10))

        state.initialize(with: [open])

        #expect(state.eventCandidates(from: [completed], detectedAt: startedAt).count == 1)
        #expect(state.eventCandidates(from: [completed], detectedAt: startedAt).count == 1)
    }

    @Test
    func recompletedReminderIsNotWrittenAgainAfterSuccess() {
        var state = SyncState(startedAt: startedAt, durationMinutes: 30)
        let open = snapshot(id: "repeat", isCompleted: false)
        let completed = snapshot(id: "repeat", completedAt: startedAt.addingTimeInterval(10))

        state.initialize(with: [open])
        #expect(state.eventCandidates(from: [completed], detectedAt: startedAt).count == 1)
        state.markSynced(reminderId: "repeat")

        _ = state.eventCandidates(from: [open], detectedAt: startedAt)
        #expect(state.eventCandidates(from: [completed], detectedAt: startedAt).isEmpty)
    }

    private func snapshot(
        id: String,
        isCompleted: Bool = true,
        completedAt: Date? = nil
    ) -> ReminderSnapshot {
        ReminderSnapshot(
            id: id,
            title: "Title",
            notes: "Notes",
            isCompleted: isCompleted,
            completedAt: completedAt
        )
    }
}
