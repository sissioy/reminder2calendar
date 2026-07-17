import Foundation

struct Config: Equatable {
    var calendarName = "Target Calendar"
    var reminderListName = "Target Reminder List"
    var durationMinutes = 30

    static func load(from directory: URL) -> Config {
        let path = directory.appendingPathComponent("config.txt").path

        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            log("No config.txt found. Using defaults.")
            return Config()
        }

        return parse(text)
    }

    static func parse(_ text: String) -> Config {
        var config = Config()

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
