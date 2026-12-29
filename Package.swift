// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Palmwave",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PalmwaveCore"),
        .executableTarget(name: "Palmwave", dependencies: ["PalmwaveCore"]),
        .testTarget(name: "PalmwaveCoreTests", dependencies: ["PalmwaveCore"]),
    ])
