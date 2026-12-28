// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AutoEdit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "AutoEdit", targets: ["AutoEdit"]),
        .executable(name: "nle-autocut", targets: ["nle-autocut"]),
        .executable(name: "nle-narrative", targets: ["nle-narrative"]),
        .executable(name: "nle-agent", targets: ["nle-agent"]),
        .executable(name: "nle-template", targets: ["nle-template"]),
        .executable(name: "nle-creative", targets: ["nle-creative"]),
        .executable(name: "nle-text3d", targets: ["nle-text3d"])
    ],
    dependencies: [
        .package(path: "../TimelineCore"),
        .package(path: "../EditTools"),
        .package(path: "../RenderPipeline"),
        // Vendored lean Swarm 0.6.6 (macro-free core + FunctionTool) used by the
        // unified AI-page agent runtime. See vendor/Swarm/Package.swift.
        .package(path: "../../vendor/Swarm")
    ],
    targets: [
        .target(
            name: "AutoEdit",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "EditTools", package: "EditTools"),
                .product(name: "RenderPipeline", package: "RenderPipeline"),
                .product(name: "Swarm", package: "Swarm")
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
        .executableTarget(
            name: "nle-narrative",
            dependencies: [
                "AutoEdit",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .executableTarget(
            name: "nle-agent",
            dependencies: [
                "AutoEdit",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .executableTarget(
            name: "nle-template",
            dependencies: [
                "AutoEdit",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .executableTarget(
            name: "nle-creative",
            dependencies: [
                "AutoEdit",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .executableTarget(
            name: "nle-text3d",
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
                .product(name: "RenderPipeline", package: "RenderPipeline"),
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "EditTools", package: "EditTools")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
