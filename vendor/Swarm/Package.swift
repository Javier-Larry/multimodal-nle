// swift-tools-version: 6.2
//
// VENDORED LEAN MANIFEST — cut pro (2026-12-28)
// Upstream: Swarm 0.6.6 (https://github.com/christopherkarani/Swarm), source
// copied from the codeload tarball at `tools/.cache/swarm-src/Swarm-0.6.6`.
//
// Why patched: upstream declares remote dependencies (swift-syntax, MCP,
// OpenTelemetry, Integrations: SwiftSoup/Wax/crypto/mutex/collections/MetalANNS).
// SwiftPM would try to git-clone from github.com, which hangs in this
// environment. cut pro only needs the macro-free core agent loop + FunctionTool
// + providers, so this manifest is a single product / single target:
//
//   - One product: `.library(name: "Swarm", targets: ["Swarm"])`.
//   - One dependency: local `.package(path: "../swift-log")` (Logging product).
//   - No remote packages, no `SwarmMacros` compiler plugin, no traits.
//   - `Swarm` target compiles core-only: identical exclusion list to upstream's
//     `SWARM_CORE_ONLY=1` / `enableIntegrationModules=false` path
//     (`swarmCoreOnlyExcludes`), so no HiveCore/Membrane/ContextCore/Wax/SwiftSoup
//     imports are reachable. Macro declarations are already `#if SWARM_MACROS`-
//     gated upstream and compile out without the `SWARM_MACROS` define.
//   - Platform `.macOS(.v26)`, Swift 6 language mode, and upstream's
//     `.enableExperimentalFeature("StrictConcurrency")` kept as-is.
//   - `Providers/FoundationModels` excluded from the Swarm target: upstream's
//     on-device/Private-Cloud-Compute provider files require the newer macOS 27
//     SDK types (`LanguageModel`, `PrivateCloudComputeLanguageModel`, ...),
//     which the macOS 26 SDK on this host does not ship. The matching call
//     sites in `Providers/DefaultInferenceProviderFactory.swift`,
//     `Tools/SemanticCompactorTool.swift`, `Tools/ToolParameterBuilder.swift`
//     and `Memory/Summarizer.swift` are compiled out with the same guard so
//     core builds cleanly. cut pro injects its own providers (OpenAI-compatible
//     DeepSeek + test mocks), so the default factory returning `nil` is fine.
//   - `Voice/AppleSpeechToText.swift`: the `@available(macOS 27.0)` capture
//     path (`CaptureInputSequenceProvider`) is removed so the file type-checks
//     against the macOS 26 SDK; it always uses the AVAudioEngine path.
//   - `Core/FoundationModelsContextOverflow.swift`: uses its string-fallback
//     path instead of the excluded `FoundationModelsErrorMapping`.
//   - `Sources/Swarm` otherwise verbatim from upstream (modulo those patches);
//     tests, Examples, Fixtures, docs, scripts and the unrelated
//     SwarmMCP/SwarmOpenTelemetry/SwarmMembrane/HiveCore targets are not
//     vendored.
import PackageDescription

let swarmCoreOnlyExcludes = [
    // cut pro patch: needs the macOS 27 SDK's FoundationModels APIs.
    "Providers/FoundationModels",
    "Integration/Wax",
    "Integration/Membrane/SessionMembraneAgentAdapter.swift",
    "Integration/Membrane/WaxMembraneStorage.swift",
    "Internal/GraphRuntime",
    "Memory/ContextCoreMemory.swift",
    "Memory/DefaultAgentMemory.swift",
    "Tools/Web",
    "Workflow/WorkflowCheckpointCodec.swift",
    "Workflow/WorkflowCheckpointStore.swift",
    "Workflow/WorkflowDurableEngine.swift",
]

let package = Package(
    name: "Swarm",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .library(name: "Swarm", targets: ["Swarm"]),
    ],
    dependencies: [
        .package(path: "../swift-log"),
    ],
    targets: [
        .target(
            name: "Swarm",
            dependencies: [
                .product(name: "Logging", package: "swift-log"),
            ],
            exclude: swarmCoreOnlyExcludes,
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
