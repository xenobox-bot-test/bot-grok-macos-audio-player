// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AudioPlayer",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "AudioPlayerCore", targets: ["AudioPlayerCore"])
    ],
    targets: [
        .target(name: "AudioPlayerCore"),
        .testTarget(
            name: "AudioPlayerCoreTests",
            dependencies: ["AudioPlayerCore"]
        )
    ]
)
