// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MediaTools",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "MediaTools", targets: ["MediaTools"]),
        .executable(name: "nle-media-tools", targets: ["nle-media-tools"])
    ],
    dependencies: [
        .package(path: "../TimelineCore"),
        .package(path: "../EditTools"),
        .package(path: "../RenderPipeline"),
        .package(path: "../AutoEdit")
    ],
    targets: [
        .target(
            name: "MediaTools",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "EditTools", package: "EditTools"),
                .product(name: "RenderPipeline", package: "RenderPipeline"),
                .product(name: "AutoEdit", package: "AutoEdit")
            ]
        ),
        .executableTarget(
            name: "nle-media-tools",
            dependencies: [
                "MediaTools",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "EditTools", package: "EditTools"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .testTarget(
            name: "MediaToolsTests",
            dependencies: [
                "MediaTools",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "EditTools", package: "EditTools"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
