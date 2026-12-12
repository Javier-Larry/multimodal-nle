// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AppUI",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AppUI", targets: ["AppUI"])
    ],
    dependencies: [
        .package(path: "../TimelineCore"),
        .package(path: "../RenderPipeline")
    ],
    targets: [
        .target(
            name: "AppUI",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "AppUITests",
            dependencies: [
                "AppUI",
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
