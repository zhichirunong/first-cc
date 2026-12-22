// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "XiaoXuanSleep",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "XiaoXuanSleep", targets: ["XiaoXuanSleep"]),
        .library(name: "SleepCore", targets: ["SleepCore"])
    ],
    targets: [
        .target(
            name: "SleepCore",
            path: "Sources/SleepCore"
        ),
        .executableTarget(
            name: "XiaoXuanSleep",
            dependencies: ["SleepCore"],
            path: "Sources/XiaoXuanSleep"
        ),
        .executableTarget(
            name: "SleepCoreTests",
            dependencies: ["SleepCore"],
            path: "Tests/SleepCoreTests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
