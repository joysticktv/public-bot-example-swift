// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JoyBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "JoyBar",
            path: "Sources/JoyBar",
            // Keep the starter in Swift 5 language mode so the AppKit delegate
            // conformances don't fight strict concurrency yet. Tighten to .v6
            // once the gateway/token layers are real.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "JoyBarTests",
            dependencies: ["JoyBar"],
            path: "Tests/JoyBarTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
