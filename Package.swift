// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TELite",
    platforms: [.macOS(.v12)],
    targets: [
        .executableTarget(
            name: "TELite",
            path: "Sources/TELite",
            resources: [.copy("Resources")]
        )
    ]
)
