import AppKit
import AutoEdit
import EditTools
import Interchange
import RenderPipeline
import SwiftUI
import TimelineCore

/// Local entry point for the capabilities that used to be library/CLI only:
/// HDR and XML delivery, Lottie rendering, audio cleanup and semantic library
/// indexing/search/transcript. The embedded Harness reaches the same functions
/// through the read/export tools registered in `AppAgentToolBridge`.
@MainActor
final class BottomLayerController: ObservableObject {
    @Published var isBusy = false
    @Published var message = "这些能力不经过云端模型；索引/转写由本机 Python sidecar 完成。"
    @Published var searchQuery = ""
    @Published var searchResults: [String] = []
    @Published var transcriptText = ""
    @Published var removalText = ""
    @Published var syncReferenceAsset = ""
    @Published var syncTargetAsset = ""
    @Published var hdrTransfer = HDRTransferFunction.hlg
    @Published var hdrWidth = 1920
    @Published var hdrHeight = 1080
    private var library: MediaLibraryService?

    func shutdown() {
        library?.shutdown()
        library = nil
    }

    func shade() -> String {
        switch hdrTransfer {
        case .hlg: "HLG"
        case .pq: "PQ"
        }
    }

    // MARK: Export

    func exportHDR(from model: TimelineDemoModel) {
        guard let url = SavePanel.choose(name: "成片-\(shade()).mov") else { return }
        let width = hdrWidth
        let height = hdrHeight
        let transfer = hdrTransfer
        let project = model.project
        let sequence = model.currentSequence
        let assets = model.assetURLs
        let frameRate = project.frameRate
        run("正在导出 \(shade()) HEVC Main10…") {
            guard let sequence else { throw BottomLayerFailure.message("没有可导出的序列。") }
            let plan = try CompositionPlan.make(sequence: sequence, in: project)
            let settings = try HDREncodeSettings(
                transferFunction: transfer,
                width: width,
                height: height,
                frameRate: frameRate,
                outputURL: url
            )
            let result = try await HDRSequenceExporter().export(
                plan: plan,
                assets: assets,
                settings: settings
            )
            return "HDR 导出完成：\(url.lastPathComponent) · \(result.width)×\(result.height) · \(self.shade()) · \(result.frameCount) 帧"
        }
    }

    func exportXML(from model: TimelineDemoModel, fcpxml: Bool) {
        let suffix = fcpxml ? "fcpxml" : "xml"
        guard let url = SavePanel.choose(name: "时间线-\(fcpxml ? "FCPXML" : "XMEML").\(suffix)") else { return }
        let project = model.project
        let sequenceID = model.sequenceID
        let assetPaths = model.assetURLs.mapValues(\.path)
        let durations = model.bottomLayerDurations()
        run("正在导出 \(fcpxml ? "Final Cut Pro FCPXML" : "Premiere XMEML")…") {
            let data: Data
            do {
                data = try fcpxml
                    ? FCPXMLExporter.export(
                        project: project,
                        sequenceID: sequenceID,
                        assetPaths: assetPaths,
                        assetDurations: durations
                    )
                    : XMEMLExporter.export(
                        project: project,
                        sequenceID: sequenceID,
                        assetPaths: assetPaths,
                        assetDurations: durations
                    )
            } catch {
                throw BottomLayerFailure.message("XML 导出失败：\(error)")
            }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                throw BottomLayerFailure.message("无法写入 \(url.lastPathComponent)：\(error.localizedDescription)")
            }
            return "\(fcpxml ? "FCPXML" : "XMEML") 已导出：\(url.lastPathComponent)（\(data.count) 字节）"
        }
    }

    func renderLottie() {
        guard let source = OpenPanel.choose(extensions: ["json"], prompt: "选择 Lottie JSON") else { return }
        let stem = source.deletingPathExtension().lastPathComponent
        guard let output = SavePanel.choose(name: "\(stem).mov") else { return }
        run("正在把 Lottie 渲染为 ProRes 4444…") {
            do {
                let document = try LottieDocument(contentsOf: source)
                _ = try await LottieExporter().export(document, to: output)
                return "Lottie 已渲染：\(output.lastPathComponent)（\(Int(document.width))×\(Int(document.height))）"
            } catch {
                throw BottomLayerFailure.message("Lottie 渲染失败：\(error)")
            }
        }
    }

    func denoiseCurrentAudio(from model: TimelineDemoModel) {
        let source: URL
        if let clip = model.selectedClip,
           let url = model.assetURLs[clip.assetID] {
            source = url
        } else if let first = model.assetURLs.values.sorted(by: { $0.path < $1.path }).first {
            source = first
        } else {
            message = "先导入素材并选中一个片段。"
            return
        }
        let stem = source.deletingPathExtension().lastPathComponent
        guard let output = SavePanel.choose(name: "\(stem)-降噪.wav") else { return }
        run("正在降噪 \(source.lastPathComponent)…") {
            do {
                let report = try await AudioDenoiser.denoise(
                    input: source,
                    output: output,
                    options: AudioDenoiseOptions(strength: 0.8)
                )
                let reduction = report.measuredNoiseReductionDB.map { String(format: "%.1f dB", $0) } ?? "—"
                return "降噪完成：\(output.lastPathComponent) · 实测降噪 \(reduction) · \(report.channelCount) 声道"
            } catch {
                throw BottomLayerFailure.message("降噪失败：\(error)")
            }
        }
    }

    // MARK: Semantic library

    func indexLibrary(_ model: TimelineDemoModel) {
        let assets = model.bottomLayerAssets()
        guard !assets.isEmpty else {
            message = "素材池为空：先导入视频、音频或图片。"
            return
        }
        run("正在本机索引 \(assets.count) 个素材（转写 + 画面语义）…") {
            let counts = try await Task.detached(priority: .userInitiated) {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                let analyses = try service.index(assets: assets)
                return (analyses.count, analyses.reduce(0) { $0 + $1.transcript.count })
            }.value
            return "索引完成：\(counts.0) 个素材 · 转写 \(counts.1) 段（本机缓存，可重复搜索）"
        }
    }

    func searchLibrary(_ model: TimelineDemoModel) {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            message = "先输入要搜索的语义描述，例如「城市夜景」。"
            return
        }
        let assets = model.bottomLayerAssets()
        run("正在搜索素材库…") {
            let matches = try await Task.detached(priority: .userInitiated) {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                return try service.search(query: query, topK: 8)
            }.value
            self.searchResults = matches.map { match in
                let name = match.displayName
                    ?? match.path.map { URL(fileURLWithPath: $0).lastPathComponent }
                    ?? String(match.assetID.prefix(8))
                let start = String(format: "%.2f", match.startSeconds)
                let end = String(format: "%.2f", match.endSeconds)
                return "\(name) · \(start)–\(end)s · 相似度 \(String(format: "%.3f", match.score)) · 镜头 \(match.sceneIndex + 1)"
            }
            if matches.isEmpty { return "没有匹配的素材；请先执行「索引素材」。" }
            return "找到 \(matches.count) 个匹配镜头。"
        }
    }

    func loadTranscript(_ model: TimelineDemoModel) {
        let project = model.project
        let sequenceID = model.sequenceID
        let assets = model.bottomLayerAssets()
        run("正在从本机转写生成时间线文字…") {
            let transcript = try await Task.detached(priority: .userInitiated) {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                let transcript = try service.timelineTranscript(
                    project: project,
                    sequenceID: sequenceID
                )
                return transcript
            }.value
            let lines = transcript.segments.map { segment in
                let start = String(format: "%.2f", EditTime.seconds(segment.destinationRange?.start ?? .zero))
                let end = String(format: "%.2f", EditTime.seconds(segment.destinationRange?.end ?? .zero))
                return "[\(start)–\(end)s] \(segment.text)"
            }
            self.transcriptText = lines.joined(separator: "\n")
            if let missing = transcript.missingAssetIDs.first {
                return "已生成 \(transcript.words.count) 个词；\(missing.prefix(8)) 等素材缺少转写，可先执行索引。"
            }
            return transcript.isEmpty
                ? "时间线没有可映射的口播文字（可能只有音乐或静音素材）。"
                : "已生成 \(transcript.words.count) 个词 / \(transcript.segments.count) 段，按剪辑后时间排列。"
        }
    }

    // MARK: Shared runner

    func run(
        _ title: String,
        onSuccess: (() -> Void)? = nil,
        work: @escaping () async throws -> String
    ) {
        guard !isBusy else { return }
        isBusy = true
        message = title
        Task {
            let succeeded: Bool
            do {
                let result = try await work()
                self.message = result
                succeeded = true
            } catch let failure as BottomLayerFailure {
                self.message = failure.text
                succeeded = false
            } catch {
                self.message = "失败：\(error.localizedDescription)"
                succeeded = false
            }
            self.isBusy = false
            if succeeded { onSuccess?() }
        }
    }
}

enum BottomLayerFailure: Error, Sendable {
    case message(String)
    var text: String {
        switch self {
        case let .message(value): value
        }
    }
}

enum SavePanel {
    @MainActor static func choose(name: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}

enum OpenPanel {
    @MainActor static func choose(extensions: [String], prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.allowedFileTypes = extensions
        panel.allowsMultipleSelection = false
        panel.message = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }
}
