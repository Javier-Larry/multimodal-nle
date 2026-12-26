// swiftlint:disable function_body_length
import EditTools
import Foundation
import MediaTools
import RenderPipeline
import TimelineCore

/// Applies one media-aware tool call to a `.mnle` document.
@main
struct MediaToolsCommand {
    @MainActor
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard
                let projectPath = value("--project", in: arguments),
                let tool = value("--tool", in: arguments)
            else {
                throw CommandError.usage
            }
            let loaded = try ProjectDocumentStore.load(
                from: URL(fileURLWithPath: projectPath)
            )
            let jsonText = value("--arguments", in: arguments) ?? "{}"
            let payload = try JSONDecoder().decode(
                JSONValue.self,
                from: Data(jsonText.utf8)
            )
            let version = value("--version", in: arguments).flatMap(Int.init) ?? 0
            var engine = MediaToolEngine(
                project: loaded.document.project,
                timelineVersion: version,
                assets: loaded.assets
            )
            let result = await engine.apply(
                MediaToolCall(
                    tool: tool,
                    arguments: payload,
                    expectedTimelineVersion: version
                )
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let output = try encoder.encode(result)
            if let text = String(data: output, encoding: .utf8) {
                print(text)
            }
            if let outputPath = value("--output", in: arguments), result.isOK {
                let document = ProjectDocument(
                    project: engine.project,
                    assetURLs: engine.assets
                )
                try ProjectDocumentStore.save(
                    document,
                    to: URL(fileURLWithPath: outputPath)
                )
            }
            if !result.isOK {
                exit(1)
            }
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func value(_ name: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name),
              index + 1 < arguments.count
        else {
            return nil
        }
        return arguments[index + 1]
    }
}

enum CommandError: Error, CustomStringConvertible {
    case usage

    var description: String {
        "usage: nle-media-tools --project <in.mnle> --tool <name> --arguments <json> [--output <out.mnle>] [--version N]"
    }
}

// swiftlint:enable function_body_length
