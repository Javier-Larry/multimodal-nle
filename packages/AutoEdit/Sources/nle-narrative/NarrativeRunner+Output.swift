import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

extension NarrativeRunner {
    static func printPlan(
        plan: NarrativePlan,
        score: NarrativeScore,
        failures: [String]
    ) {
        print(
            String(
                format: "口播 %d 镜 · B-roll %d 个 · %.1fs",
                score.speechShotCount,
                score.overlayShotCount,
                EditTime.seconds(plan.totalDuration)
            )
        )
        print(
            String(
                format: "转写覆盖 %.2f · 视觉相关 %.2f（cos %.2f）",
                score.transcriptCoverage,
                score.visualRelevance,
                plan.meanCosine
            )
        )
        if failures.isEmpty {
            print("结构 gate：通过")
        } else {
            print("结构 gate：未通过 · \(failures.joined(separator: "；"))")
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
        _ report: NarrativeReport,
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
