import Testing
@testable import ReminderCalendarSync

@Suite
struct ConfigTests {
    @Test
    func defaults() {
        #expect(Config() == Config.parse(""))
    }

    @Test
    func parsesSupportedValues() {
        let config = Config.parse(
            """
            calendarName=Work=Log
            reminderListName=Completed Work
            durationMinutes=45
            """
        )

        #expect(config.calendarName == "Work=Log")
        #expect(config.reminderListName == "Completed Work")
        #expect(config.durationMinutes == 45)
    }

    @Test
    func ignoresCommentsMalformedLinesAndUnknownKeys() {
        let config = Config.parse(
            """
            # Local settings
            invalid line
            unknown=value
            calendarName=Work
            """
        )

        #expect(config.calendarName == "Work")
        #expect(config.reminderListName == "Target Reminder List")
        #expect(config.durationMinutes == 30)
    }

    @Test
    func invalidDurationUsesDefault() {
        let config = Config.parse("durationMinutes=invalid")

        #expect(config.durationMinutes == 30)
    }
}
