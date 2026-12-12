// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AutoEdit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AutoEdit", targets: ["AutoEdit"]),
        .executable(name: "nle-autocut", targets: ["nle-autocut"])
    ],
    dependencies: [
        .package(path: "../TimelineCore"),
        .package(path: "../EditTools"),
        .package(path: "../RenderPipeline")
    ],
    targets: [
        .target(
            name: "AutoEdit",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "EditTools", package: "EditTools"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .executableTarget(
            name: "nle-autocut",
            dependencies: [
                "AutoEdit",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .testTarget(
            name: "AutoEditTests",
            dependencies: [
                "AutoEdit",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "EditTools", package: "EditTools")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
