// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TimelineCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TimelineCore", targets: ["TimelineCore"])
    ],
    targets: [
        .target(name: "TimelineCore"),
        .testTarget(name: "TimelineCoreTests", dependencies: ["TimelineCore"])
    ],
    swiftLanguageModes: [.v6]
)
