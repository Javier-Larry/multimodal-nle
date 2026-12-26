// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Interchange",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "Interchange", targets: ["Interchange"]),
        .executable(name: "nle-interchange", targets: ["nle-interchange"])
    ],
    dependencies: [
        .package(path: "../TimelineCore"),
        .package(path: "../RenderPipeline")
    ],
    targets: [
        .target(
            name: "Interchange",
            dependencies: [
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        ),
        .executableTarget(
            name: "nle-interchange",
            dependencies: [
                "Interchange",
                .product(name: "TimelineCore", package: "TimelineCore"),
                .product(name: "RenderPipeline", package: "RenderPipeline")
            ]
        ),
        .testTarget(
            name: "InterchangeTests",
            dependencies: [
                "Interchange",
                .product(name: "TimelineCore", package: "TimelineCore")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
