import Darwin
import Foundation

@main
struct ReminderCalendarSyncApplication {
    @MainActor
    static func main() async {
        let config = Config.load(from: executableDirectory())
        let sync = ReminderCalendarSync(config: config)
        let command = CommandLine.arguments.dropFirst().first

        do {
            if command == "diagnose" {
                try await sync.diagnose()
            } else if command == "test-calendar" {
                try await sync.testCalendarCreate()
            } else {
                try await sync.start()
            }
        } catch {
            log("Error: \(error)")
            exit(1)
        }
    }
}

func executableDirectory() -> URL {
    let path = CommandLine.arguments[0]
    let executable: URL

    if path.hasPrefix("/") {
        executable = URL(fileURLWithPath: path)
    } else {
        executable = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(path)
    }

    return executable.standardizedFileURL.deletingLastPathComponent()
}
