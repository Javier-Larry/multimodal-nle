// swiftlint:disable function_body_length type_body_length
import AutoEdit
import AVFoundation
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// Headless auto-cut command.
///
/// It analyzes the music, plans candidates, scores them, refines the winner,
/// writes a `.mnle` proposal, exports the MP4, and probes the result. The same
/// path the agent loop will use, minus the transport.
@main
struct AutoCutCommand {
    @MainActor
    static func main() async {
        do {
            let options = try AutoCutOptions(arguments: CommandLine.arguments)
            try await run(options)
        } catch let error as AutoCutOptions.ParseError {
            if case .help = error {
                printUsage()
                return
            }
            FileHandle.standardError.write(Data("error: \(error.message)\n".utf8))
            printUsage()
            exit(1)
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    private struct Prepared {
        let catalog: MediaCatalog
        let beats: BeatGrid
        let musicStructure: MusicStructure?
        let brief: CreativeBrief
    }

    private struct Delivered {
        let probe: ExportProbeResult
        let delivery: DeliveryCheckReport
        let fileSizeBytes: Int
    }

    @MainActor
    private static func run(_ options: AutoCutOptions) async throws {
        let prepared = try await prepare(options)
        let outcome = try AutoCutLoop(
            catalog: prepared.catalog,
            brief: prepared.brief,
            beats: prepared.beats,
            frameRate: options.frameRate,
            musicStructure: prepared.musicStructure
        ).run()
        printOutcome(outcome)

        let delivered = try await deliver(
            outcome: outcome,
            options: options,
            brief: prepared.brief
        )
        printProbe(delivered.probe)
        printDelivery(delivered.delivery)
        let report = AutoCutReport.make(
            outcome: outcome,
            brief: prepared.brief,
            beats: prepared.beats,
            export: delivered.probe,
            outputPath: options.outputURL.path,
            fileSizeBytes: delivered.fileSizeBytes,
            musicStructure: prepared.musicStructure,
            deliveryCheck: delivered.delivery
        )
        try writeReport(report, to: options.reportURL)
        print("报告 \(options.reportURL.path)")

        if !outcome.passedGates || !delivered.probe.passed || !delivered.delivery.passed {
            exit(1)
        }
    }

    private static func prepare(
        _ options: AutoCutOptions
    ) async throws -> Prepared {
        let catalog = try await MediaCatalog.load(
            urls: dedupe(options.assetURLs + [options.musicURL])
        )
        guard let music = catalog.assets.first(
            where: { $0.url == options.musicURL }
        ) else {
            throw AutoCutOptions.ParseError.message("music file was not catalogued")
        }
        print("素材 \(max(0, catalog.assets.count - 1)) 个 · 音乐 \(music.displayName)")

        let beats = try await BeatAnalyzer().analyze(url: options.musicURL)
        print(String(format: "节拍 %.1f BPM · 检测到 %d 拍", beats.bpm, beats.beats.count))
        let structure = try? await MusicStructureAnalyzer().analyze(url: options.musicURL)
        if let structure {
            let labels = structure.sections.map(\.label.rawValue).joined(separator: " → ")
            print(
                String(
                    format: "音乐结构 %.2f 置信度 · %@",
                    structure.confidence,
                    labels
                )
            )
        }
        let mustInclude = try options.mustIncludeNames.map { name in
            guard let asset = catalog.assets.first(
                where: { $0.displayName == name || $0.url.lastPathComponent == name }
            ) else {
                throw AutoCutOptions.ParseError.message("must include asset not found: \(name)")
            }
            return asset.id
        }
        let brief = try options.makeBrief(
            musicAssetID: music.id,
            mustInclude: mustInclude
        )
        print(
            "简报：\(brief.style.rawValue) / \(brief.pacing.rawValue) / "
                + "\(EditTime.seconds(brief.targetDuration))s / "
                + "\(brief.platform.rawValue) / \(brief.maxCandidates) 个候选"
        )
        return Prepared(
            catalog: catalog,
            beats: beats,
            musicStructure: structure,
            brief: brief
        )
    }

    private static func printOutcome(_ outcome: AutoCutOutcome) {
        for candidate in outcome.candidates.sorted(by: { $0.rank > $1.rank }) {
            let alignment = candidate.score.beatAlignment
                .map { String(format: "%.2f", $0) } ?? "-"
            print(
                String(
                    format: "  %@  rank %.3f  对齐 %@  节奏 %.2f  %d 镜",
                    candidate.plan.name,
                    candidate.rank,
                    alignment,
                    candidate.score.pacingFit,
                    candidate.score.shotCount
                )
            )
        }
        print("胜者：\(outcome.winner.plan.name)")
        for refinement in outcome.refinements {
            print(
                String(
                    format: "  精炼 %d：%@  %.3f → %.3f",
                    refinement.step,
                    refinement.description,
                    refinement.rankBefore,
                    refinement.rankAfter
                )
            )
        }
        if outcome.passedGates {
            print(
                "收敛：是 · \(stopReasonText(outcome.stopReason))"
                    + " · 精炼 \(outcome.refinements.count) 轮"
            )
        } else {
            print(
                "收敛：否 · 停在最佳候选 · \(stopReasonText(outcome.stopReason))"
                    + " · 精炼 \(outcome.refinements.count) 轮"
            )
            print("结构 gate：未通过 · \(outcome.gateFailures.joined(separator: "；"))")
        }
    }

    private static func stopReasonText(_ reason: AutoCutStopReason) -> String {
        switch reason {
        case .gatesSatisfied:
            "结构 gate 已满足"
        case .noImprovement:
            "没有更大的局部改进"
        case .refinementLimit:
            "精炼轮次用完"
        }
    }

    @MainActor
    private static func deliver(
        outcome: AutoCutOutcome,
        options: AutoCutOptions,
        brief: CreativeBrief
    ) async throws -> Delivered {
        let compiled = outcome.winner.compiled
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
            width: options.platform.width,
            height: options.platform.height,
            frameRate: options.frameRate,
            outputURL: options.outputURL
        )
        let result = try await SequenceExporter().export(
            plan: plan,
            assets: compiled.assets,
            settings: settings
        )
        print("导出 \(result.url.path) (\(result.width)x\(result.height), \(result.fileSize) bytes)")

        let renderSettings = try RenderSettings(
            width: options.platform.width,
            height: options.platform.height,
            frameRate: options.frameRate
        )
        let probe = try await ExportProbe.probe(
            url: options.outputURL,
            expectedDuration: brief.targetDuration,
            plan: plan,
            assets: compiled.assets,
            settings: renderSettings
        )
        var expectations = DeliveryCheckExpectations(
            expectedDuration: brief.targetDuration,
            expectedWidth: options.platform.width,
            expectedHeight: options.platform.height,
            expectedFrameRate: options.frameRate
        )
        expectations.checkSilence = true
        let delivery = await DeliveryCheck.check(
            url: options.outputURL,
            expectations: expectations
        )
        return Delivered(
            probe: probe,
            delivery: delivery,
            fileSizeBytes: Int(result.fileSize)
        )
    }

    private static func printProbe(_ probe: ExportProbeResult) {
        if probe.passed {
            let luma = probe.sampleLuma.map { String(format: "%.2f", $0) }
            print("导出探测：通过 · 亮度 \(luma.joined(separator: " / "))")
        } else {
            print("导出探测：未通过 · \(probe.issues.joined(separator: "；"))")
        }
    }

    private static func printDelivery(_ report: DeliveryCheckReport) {
        if report.passed {
            let lufs = report.integratedLufs
                .map { String(format: "%.1f LUFS", $0) } ?? "-"
            let peak = report.truePeakDbtp
                .map { String(format: "%.2f dBTP", $0) } ?? "-"
            print(
                "成片检查：通过 · \(report.width ?? 0)x\(report.height ?? 0) · "
                    + "\(lufs) · \(peak) · 采样 \(report.sampledFrameCount) 帧"
            )
        } else {
            print("成片检查：未通过 · \(report.errors.map(\.message).joined(separator: "；"))")
        }
        for warning in report.warnings {
            print("成片警告：\(warning.message)")
        }
    }

    private static func dedupe(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let standardized = url.standardizedFileURL
            if seen.insert(standardized.path).inserted {
                result.append(standardized)
            }
        }
        return result
    }

    private static func writeReport(
        _ report: AutoCutReport,
        to url: URL
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
        } catch {
            FileHandle.standardError.write(
                Data("warning: could not write report: \(error)\n".utf8)
            )
        }
    }

    private static func printUsage() {
        print(
            """
            用法：nle-autocut --music <音乐> --assets <素材1,素材2,...> [选项]

              --music <path>        背景音乐（必需，用于节拍分析）
              --assets <a,b,...>    画面素材，逗号分隔；可重复 --asset
              --style <name>        energetic | cinematic | vlog | documentary
              --pacing <name>       fastCut | moderate | slowBurn
              --duration <seconds>  目标时长，默认 15
              --platform <name>     horizontal16x9 | vertical9x16 | square1x1
              --candidates <n>      候选数量 1...8，默认 4
              --seed <n>            随机种子，默认 42
              --must <filename>     必用素材文件名，可重复
              --frame-rate <n>      帧率，默认 30
              --output <mp4>        成片路径，默认 autocut.mp4
              --project <mnle>      工程路径，默认与成片同名
              --report <json>       评分报告路径，默认 <成片名>-report.json
            """
        )
    }
}

// swiftlint:enable function_body_length type_body_length
