// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AudioVolumeManager",
    platforms: [.macOS("14.2")], // Core Audio process taps exist since macOS 14.2
    targets: [
        .executableTarget(
            name: "AudioVolumeManager",
            path: "Sources/AudioVolumeManager"
        ),
    ]
)
