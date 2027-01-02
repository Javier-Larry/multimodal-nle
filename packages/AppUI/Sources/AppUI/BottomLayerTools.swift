import AutoEdit
import EditTools
import Foundation
import Interchange
import RenderPipeline
import TimelineCore

/// Handlers for the seven bottom-layer tools served over the private MCP
/// bridge. They are read/export operations: none increments timeline_version.
/// Outputs are confined to the project directory so the model cannot write
/// arbitrary paths through this surface.
extension TimelineDemoModel {
    func callBottomLayerTool(_ tool: String, arguments: JSONValue) async -> Data {
        if let handled = await callBottomLayerEditTool(tool, arguments: arguments) {
            return handled
        }
        do {
            let text = try await bottomLayerToolText(tool, arguments: arguments)
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: true, text: text, isError: false)
            )
        } catch let failure as BottomLayerFailure {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: true, text: failure.text, isError: true)
            )
        } catch {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(
                    succeeded: true,
                    text: "工具执行失败：\(error.localizedDescription)",
                    isError: true
                )
            )
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func bottomLayerToolText(_ tool: String, arguments: JSONValue) async throws -> String {
        switch tool {
        case "index_media_library":
            let assets = bottomLayerAssets()
            guard !assets.isEmpty else { throw BottomLayerFailure.message("素材池为空，请先导入素材。") }
            let (count, segments) = try await Task.detached {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                let analyses = try service.index(assets: assets)
                return (analyses.count, analyses.reduce(0) { $0 + $1.transcript.count })
            }.value
            return "已索引 \(count) 个素材，共 \(segments) 个转写片段（本机缓存）。"

        case "search_media_library":
            guard let query = stringArgument("query", arguments), !query.isEmpty else {
                throw BottomLayerFailure.message("search_media_library 需要非空的 query。")
            }
            let topK = intArgument("top_k", arguments) ?? 5
            let assets = bottomLayerAssets()
            let matches = try await Task.detached {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                return try service.search(query: query, topK: min(max(topK, 1), 50))
            }.value
            let rows: [[String: Any]] = matches.map { match in
                [
                    "asset_id": match.assetID,
                    "name": match.displayName ?? URL(fileURLWithPath: match.path ?? "").lastPathComponent,
                    "path": match.path ?? "",
                    "start_seconds": match.startSeconds,
                    "end_seconds": match.endSeconds,
                    "score": match.score,
                    "scene_index": match.sceneIndex
                ]
            }
            return try jsonString(rows)

        case "get_timeline_transcript":
            let project = self.project
            let sequenceID = self.sequenceID
            let assets = bottomLayerAssets()
            return try await Task.detached {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                let transcript = try service.timelineTranscript(project: project, sequenceID: sequenceID)
                return String(bytes: try JSONEncoder().encode(transcript), encoding: .utf8) ?? "{}"
            }.value

        case "export_hdr_timeline":
            let output = try outputURL(required: "output_path", arguments: arguments)
            guard let sequence = currentSequence else { throw BottomLayerFailure.message("没有可导出的序列。") }
            let plan = try CompositionPlan.make(sequence: sequence, in: project)
            let transfer: HDRTransferFunction = stringArgument("transfer", arguments) == "pq" ? .pq : .hlg
            let width = intArgument("width", arguments) ?? 1920
            let height = intArgument("height", arguments) ?? 1080
            let settings: HDREncodeSettings
            do {
                settings = try HDREncodeSettings(
                    transferFunction: transfer,
                    width: width,
                    height: height,
                    frameRate: project.frameRate,
                    outputURL: output
                )
            } catch {
                throw BottomLayerFailure.message("HDR 参数无效：\(error.localizedDescription)")
            }
            let assets = assetURLs
            let result = try await HDRSequenceExporter().export(plan: plan, assets: assets, settings: settings)
            let label = result.transferFunction.rawValue.uppercased()
            return "HDR 已导出：\(output.path) · \(result.width)×\(result.height) · \(label) · \(result.frameCount) 帧"

        case "export_timeline_xml":
            let output = try outputURL(required: "output_path", arguments: arguments)
            let fcpxml = (stringArgument("format", arguments) ?? "fcpxml") == "fcpxml"
            let paths = assetURLs.mapValues(\.path)
            let durations = bottomLayerDurations()
            do {
                let data = try fcpxml
                    ? FCPXMLExporter.export(
                        project: project,
                        sequenceID: sequenceID,
                        assetPaths: paths,
                        assetDurations: durations
                    )
                    : XMEMLExporter.export(
                        project: project,
                        sequenceID: sequenceID,
                        assetPaths: paths,
                        assetDurations: durations
                    )
                try data.write(to: output, options: .atomic)
            } catch {
                throw BottomLayerFailure.message("XML 导出失败：\(error)")
            }
            return "\(fcpxml ? "FCPXML" : "XMEML") 已导出：\(output.path)"

        case "render_lottie_file":
            let input = try inputURL(required: "input_path", arguments: arguments)
            let output = try outputURL(required: "output_path", arguments: arguments)
            let document: LottieDocument
            do {
                document = try LottieDocument(contentsOf: input)
                _ = try await LottieExporter().export(document, to: output)
            } catch {
                throw BottomLayerFailure.message("Lottie 渲染失败：\(error)")
            }
            return "Lottie 已渲染：\(output.path)"

        case "denoise_media_audio":
            let output = try outputURL(required: "output_path", arguments: arguments)
            let input: URL
            if stringArgument("input_path", arguments) != nil {
                input = try inputURL(required: "input_path", arguments: arguments)
            } else if let first = assetURLs.values.sorted(by: { $0.path < $1.path }).first {
                input = first
            } else {
                throw BottomLayerFailure.message("没有可降噪的素材。")
            }
            let strength = doubleArgument("strength", arguments) ?? 0.8
            let options = AudioDenoiseOptions(strength: Float(min(max(strength, 0), 1)))
            do {
                let report = try await AudioDenoiser.denoise(input: input, output: output, options: options)
                return "已降噪：\(output.path) · \(report.channelCount) 声道 · \(String(format: "%.2f", report.durationSeconds)) 秒"
            } catch {
                throw BottomLayerFailure.message("降噪失败：\(error)")
            }

        default:
            throw BottomLayerFailure.message("未知能力工具：\(tool)")
        }
    }

    // MARK: Arguments and sandbox

    func stringArgument(_ name: String, _ arguments: JSONValue) -> String? {
        guard case let .object(fields) = arguments,
              case let .string(value)? = fields[name] else { return nil }
        return value
    }

    func intArgument(_ name: String, _ arguments: JSONValue) -> Int? {
        guard case let .object(fields) = arguments else { return nil }
        switch fields[name] {
        case let .integer(value)?: return Int(exactly: value)
        case let .number(value)?: return Int(exactly: value)
        default: return nil
        }
    }

    func doubleArgument(_ name: String, _ arguments: JSONValue) -> Double? {
        guard case let .object(fields) = arguments else { return nil }
        switch fields[name] {
        case let .number(value)?: return value
        case let .integer(value)?: return Double(value)
        default: return nil
        }
    }

    func jsonString(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    func bottomLayerRoot() -> URL {
        if let projectURL {
            return projectURL.deletingLastPathComponent()
        }
        let directory = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Documents/MultimodalNLE", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func outputURL(required name: String, arguments: JSONValue) throws -> URL {
        guard let path = stringArgument(name, arguments), !path.isEmpty else {
            throw BottomLayerFailure.message("缺少参数 \(name)。")
        }
        let root = bottomLayerRoot().standardizedFileURL.resolvingSymlinksInPath()
        let candidate = path.hasPrefix("/")
            ? URL(fileURLWithPath: path).standardizedFileURL
            : root.appendingPathComponent(path).standardizedFileURL
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard candidate.path.hasPrefix(prefix) else {
            throw BottomLayerFailure.message("输出路径必须在当前工程目录（\(root.path)）内，收到：\(path)")
        }
        return candidate
    }

    func inputURL(required name: String, arguments: JSONValue) throws -> URL {
        guard let path = stringArgument(name, arguments), !path.isEmpty else {
            throw BottomLayerFailure.message("缺少参数 \(name)。")
        }
        let root = bottomLayerRoot().standardizedFileURL.resolvingSymlinksInPath()
        let candidate = path.hasPrefix("/")
            ? URL(fileURLWithPath: path).standardizedFileURL
            : root.appendingPathComponent(path).standardizedFileURL
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard candidate.path.hasPrefix(prefix) else {
            throw BottomLayerFailure.message("输入路径必须在当前工程目录（\(root.path)）内，收到：\(path)")
        }
        guard FileManager.default.fileExists(atPath: candidate.path) else {
            throw BottomLayerFailure.message("输入文件不存在：\(candidate.path)")
        }
        return candidate
    }
}
