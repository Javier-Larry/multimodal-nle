// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppUI",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "AppUI", targets: ["AppUI"])
    ],
    dependencies: [
        .package(path: "../TimelineCore"),
        .package(path: "../RenderPipeline"),
        .package(path: "../AutoEdit"),
        .package(path: "../MediaTools"),
        .package(path: "../Interchange")
    ],
    targets: [
        .target(
            name: "AppUI",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline"),
                .product(name: "AutoEdit", package: "AutoEdit"),
                .product(name: "MediaTools", package: "MediaTools"),
                .product(name: "Interchange", package: "Interchange")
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
