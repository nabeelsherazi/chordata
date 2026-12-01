// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Chordata",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ChordataCore"),
        .executableTarget(name: "Chordata", dependencies: ["ChordataCore"]),
        .testTarget(name: "ChordataCoreTests", dependencies: ["ChordataCore"]),
    ]
)
