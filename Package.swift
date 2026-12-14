// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Earmark",
    platforms: [.macOS("14.2")],
    targets: [
        .target(name: "EarmarkCore"),
        .executableTarget(name: "Earmark", dependencies: ["EarmarkCore"]),
        .testTarget(name: "EarmarkCoreTests", dependencies: ["EarmarkCore"]),
    ],
    swiftLanguageModes: [.v5]
)
