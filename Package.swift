// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AudioPlayer",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "AudioPlayerCore", targets: ["AudioPlayerCore"]),
        .library(name: "AudioPlayerUI", targets: ["AudioPlayerUI"]),
        .executable(name: "AudioPlayerApp", targets: ["AudioPlayerApp"])
    ],
    targets: [
        .target(name: "AudioPlayerCore"),
        .target(
            name: "AudioPlayerUI",
            dependencies: ["AudioPlayerCore"]
        ),
        .executableTarget(
            name: "AudioPlayerApp",
            dependencies: ["AudioPlayerUI", "AudioPlayerCore"]
        ),
        .testTarget(
            name: "AudioPlayerCoreTests",
            dependencies: ["AudioPlayerCore"]
        ),
        .testTarget(
            name: "AudioPlayerUITests",
            dependencies: ["AudioPlayerUI", "AudioPlayerCore"]
        )
    ]
)
