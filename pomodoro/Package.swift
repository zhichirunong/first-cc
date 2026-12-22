// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Pomodoro",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Pomodoro", targets: ["Pomodoro"]),
        .library(name: "PomodoroCore", targets: ["PomodoroCore"])
    ],
    targets: [
        .target(
            name: "PomodoroCore",
            path: "Sources/PomodoroCore"
        ),
        .executableTarget(
            name: "Pomodoro",
            dependencies: ["PomodoroCore"],
            path: "Sources/Pomodoro"
        ),
        .executableTarget(
            name: "PomodoroCoreTests",
            dependencies: ["PomodoroCore"],
            path: "Tests/PomodoroCoreTests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
