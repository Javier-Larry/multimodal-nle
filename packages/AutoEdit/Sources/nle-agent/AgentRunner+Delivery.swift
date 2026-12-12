import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

extension AgentRunner {
    @MainActor
    static func deliver(
        compiled: CompiledEdit,
        options: AgentOptions
    ) async throws -> Delivered {
        let document = ProjectDocument(
            project: compiled.project,
            assetURLs: compiled.assets,
            durations: compiled.durations
        )
        try ProjectDocumentStore.save(document, to: options.projectURL)
        print("工程 \(options.projectURL.path)")

        let plan = try CompositionPlan.make(
            sequence: compiled.sequence,
            in: compiled.project
        )
        let settings = try ExportSettings(
            codec: .h264,
            width: 1920,
            height: 1080,
            frameRate: options.frameRate,
            outputURL: options.outputURL
        )
        let result = try await SequenceExporter().export(
            plan: plan,
            assets: compiled.assets,
            settings: settings
        )
        print(
            "导出 \(result.url.path) (\(result.width)x\(result.height),"
                + " \(result.fileSize) bytes)"
        )
        let renderSettings = try RenderSettings(
            width: 1920,
            height: 1080,
            frameRate: options.frameRate
        )
        let probe = try await ExportProbe.probe(
            url: options.outputURL,
            expectedDuration: compiled.plan.targetDuration,
            plan: plan,
            assets: compiled.assets,
            settings: renderSettings
        )
        return Delivered(probe: probe, fileSizeBytes: Int(result.fileSize))
    }

    static func printProbe(_ probe: ExportProbeResult) {
        if probe.passed {
            let luma = probe.sampleLuma.map { String(format: "%.2f", $0) }
            print("导出探测：通过 · 亮度 \(luma.joined(separator: " / "))")
        } else {
            print("导出探测：未通过 · \(probe.issues.joined(separator: "；"))")
        }
    }

    static func writeReport(
        _ report: AgentRunReport,
        to url: URL
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}
