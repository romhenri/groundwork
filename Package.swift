// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Groundwork",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "GroundworkCore"),
        .executableTarget(name: "Groundwork", dependencies: ["GroundworkCore"]),
        .testTarget(name: "GroundworkCoreTests", dependencies: ["GroundworkCore"], resources: [.copy("Fixtures")]),
    ]
)
