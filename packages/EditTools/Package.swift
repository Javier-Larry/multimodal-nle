// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EditTools",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "EditTools", targets: ["EditTools"])
    ],
    dependencies: [
        .package(path: "../TimelineCore")
    ],
    targets: [
        .target(
            name: "EditTools",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        ),
        .testTarget(
            name: "EditToolsTests",
            dependencies: [
                "EditTools",
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        ),
        .executableTarget(
            name: "nle-tools",
            dependencies: [
                "EditTools",
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
