import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

extension TemplateRunner {
    @MainActor
    static func deliver(
        compiled: CompiledTemplate,
        options: TemplateOptions
    ) async throws -> Delivered {
        let document = ProjectDocument(
            project: compiled.project,
            assetURLs: compiled.assets,
            durations: compiled.durations
        )
        try ProjectDocumentStore.save(document, to: options.projectURL)
        print("工程 \(options.projectURL.path)")
        let composition = try CompositionPlan.make(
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
            plan: composition,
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
            expectedDuration: compiled.plan.totalDuration,
            plan: composition,
            assets: compiled.assets,
            settings: renderSettings
        )
        return Delivered(probe: probe, fileSizeBytes: Int(result.fileSize))
    }

    static func printSummary(_ planned: Planned) {
        print(
            "模板 \(planned.plan.template.displayName) · 镜头 "
                + "\(planned.plan.speech.count) · B-roll "
                + "\(planned.plan.overlays.count) · 文字 "
                + "\(planned.plan.texts.count)"
        )
        print(
            String(
                format: "覆盖率 %.2f · 片头 %@ · 片尾 %@ · %.1fs",
                planned.score.transcriptCoverage,
                planned.score.hasIntro ? "有" : "无",
                planned.score.hasOutro ? "有" : "无",
                EditTime.seconds(planned.plan.totalDuration)
            )
        )
        if let fit = planned.score.blueprintFit {
            print(String(format: "蓝图符合度 %.2f", fit))
            for finding in planned.score.blueprintFindings ?? [] {
                print("蓝图提示：[\(finding.severity.rawValue)] \(finding.message)")
            }
        }
        if let structure = planned.plan.musicStructure {
            let labels = structure.sections.map(\.label.rawValue).joined(separator: " → ")
            print(
                String(
                    format: "音乐结构 %.2f 置信度 · %@",
                    structure.confidence,
                    labels
                )
            )
        }
        if planned.failures.isEmpty {
            print("结构 gate：通过")
        } else {
            print("结构 gate：未通过 · \(planned.failures.joined(separator: "；"))")
        }
        for warning in planned.plan.warnings {
            print("提示：\(warning)")
        }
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
        _ report: TemplateRunReport,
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
