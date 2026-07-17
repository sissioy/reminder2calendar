// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "ReminderCalendarSync",
    platforms: [
        .macOS(.v10_15)
    ],
    products: [
        .executable(
            name: "reminder-calendar-sync",
            targets: ["ReminderCalendarSync"]
        )
    ],
    targets: [
        .executableTarget(
            name: "ReminderCalendarSync",
            path: "Sources/ReminderCalendarSync"
        ),
        .testTarget(
            name: "ReminderCalendarSyncTests",
            dependencies: ["ReminderCalendarSync"],
            path: "Tests/ReminderCalendarSyncTests"
        )
    ]
)
