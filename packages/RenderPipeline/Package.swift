// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RenderPipeline",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "RenderPipeline", targets: ["RenderPipeline"])
    ],
    dependencies: [
        .package(path: "../TimelineCore")
    ],
    targets: [
        .target(
            name: "RenderPipeline",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        ),
        .testTarget(
            name: "RenderPipelineTests",
            dependencies: ["RenderPipeline"]
        ),
        .executableTarget(
            name: "nle-export",
            dependencies: [
                "RenderPipeline",
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        ),
        .executableTarget(
            name: "nle-loudness",
            dependencies: ["RenderPipeline"]
        )
    ],
    swiftLanguageModes: [.v6]
)
