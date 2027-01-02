import Foundation
import Interchange
import RenderPipeline
import TimelineCore

/// Converts between `.mnle` documents and OpenTimelineIO JSON.
@main
struct InterchangeCommand {
    static func main() {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard let mode = arguments.first else {
                throw CommandError.usage
            }
            switch mode {
            case "export":
                try export(arguments)
            case "import":
                try importTimeline(arguments)
            case "srt":
                try exportSubtitles(arguments, format: "srt")
            case "vtt":
                try exportSubtitles(arguments, format: "vtt")
            case "fcpxml":
                try exportXML(arguments, format: "fcpxml")
            case "xmeml":
                try exportXML(arguments, format: "xmeml")
            default:
                throw CommandError.usage
            }
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func export(_ arguments: [String]) throws {
        guard
            let projectPath = value("--project", in: arguments),
            let outputPath = value("--output", in: arguments)
        else {
            throw CommandError.usage
        }
        let loaded = try ProjectDocumentStore.load(
            from: URL(fileURLWithPath: projectPath)
        )
        var paths: [AssetID: String] = [:]
        var durations: [AssetID: RationalTime] = [:]
        for asset in loaded.document.assets {
            paths[asset.id] = asset.path
            if let duration = asset.duration {
                durations[asset.id] = duration
            }
        }
        let sequenceID: SequenceID?
        if let selector = value("--sequence", in: arguments) {
            guard let match = loaded.document.project.sequences.first(where: {
                $0.name == selector || $0.id.description == selector.lowercased()
            }) else {
                throw CommandError.sequenceNotFound(selector)
            }
            sequenceID = match.id
        } else {
            sequenceID = nil
        }
        let data = try OTIOExporter.export(
            project: loaded.document.project,
            sequenceID: sequenceID,
            assetPaths: paths,
            assetDurations: durations
        )
        try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        print("exported \(outputPath) (\(data.count) bytes)")
    }

    private static func importTimeline(_ arguments: [String]) throws {
        guard
            let inputPath = value("--input", in: arguments),
            let outputPath = value("--output", in: arguments)
        else {
            throw CommandError.usage
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: inputPath))
        let result = try OTIOImporter.decode(data)
        let assets = result.assetPaths
            .map { id, path in
                AssetReference(
                    id: id,
                    displayName: URL(fileURLWithPath: path).lastPathComponent,
                    path: path,
                    bookmark: nil
                )
            }
            .sorted { $0.path < $1.path }
        let document = ProjectDocument(project: result.project, assets: assets)
        try ProjectDocumentStore.save(
            document,
            to: URL(fileURLWithPath: outputPath)
        )
        print(
            "imported \(outputPath) "
                + "(\(result.project.sequences.count) sequences, "
                + "\(result.project.sequences.first?.tracks.count ?? 0) tracks)"
        )
        for warning in result.warnings {
            print("warning: \(warning)")
        }
    }

    private static func exportSubtitles(
        _ arguments: [String],
        format: String
    ) throws {
        guard
            let projectPath = value("--project", in: arguments),
            let outputPath = value("--output", in: arguments)
        else {
            throw CommandError.usage
        }
        let loaded = try ProjectDocumentStore.load(
            from: URL(fileURLWithPath: projectPath)
        )
        let sequenceID: SequenceID?
        if let selector = value("--sequence", in: arguments) {
            guard let match = loaded.document.project.sequences.first(where: {
                $0.name == selector || $0.id.description == selector.lowercased()
            }) else {
                throw CommandError.sequenceNotFound(selector)
            }
            sequenceID = match.id
        } else {
            sequenceID = nil
        }
        let text = format == "srt"
            ? try SubtitleExporter.srt(
                project: loaded.document.project,
                sequenceID: sequenceID
            )
            : try SubtitleExporter.vtt(
                project: loaded.document.project,
                sequenceID: sequenceID
            )
        try Data(text.utf8).write(
            to: URL(fileURLWithPath: outputPath),
            options: .atomic
        )
        print("exported \(outputPath) (\(format))")
    }

    private static func exportXML(_ arguments: [String], format: String) throws {
        guard
            let projectPath = value("--project", in: arguments),
            let outputPath = value("--output", in: arguments)
        else {
            throw CommandError.usage
        }
        let loaded = try ProjectDocumentStore.load(
            from: URL(fileURLWithPath: projectPath)
        )
        var paths: [AssetID: String] = [:]
        var durations: [AssetID: RationalTime] = [:]
        for asset in loaded.document.assets {
            paths[asset.id] = asset.path
            if let duration = asset.duration {
                durations[asset.id] = duration
            }
        }
        let sequenceID: SequenceID?
        if let selector = value("--sequence", in: arguments) {
            guard let match = loaded.document.project.sequences.first(where: {
                $0.name == selector || $0.id.description == selector.lowercased()
            }) else {
                throw CommandError.sequenceNotFound(selector)
            }
            sequenceID = match.id
        } else {
            sequenceID = nil
        }
        let data = format == "fcpxml"
            ? try FCPXMLExporter.export(
                project: loaded.document.project,
                sequenceID: sequenceID,
                assetPaths: paths,
                assetDurations: durations
            )
            : try XMEMLExporter.export(
                project: loaded.document.project,
                sequenceID: sequenceID,
                assetPaths: paths,
                assetDurations: durations
            )
        try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        print("exported \(outputPath) (\(format), \(data.count) bytes)")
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
    case sequenceNotFound(String)

    var description: String {
        switch self {
        case .usage:
            "usage: nle-interchange export --project <in.mnle> --output <out.otio> [--sequence <name|id>] "
                + "| import --input <in.otio> --output <out.mnle> "
                + "| fcpxml --project <in.mnle> --output <out.fcpxml> [--sequence <name|id>] "
                + "| xmeml --project <in.mnle> --output <out.xml> [--sequence <name|id>] "
                + "| srt|vtt --project <in.mnle> --output <out>"
        case let .sequenceNotFound(selector):
            "sequence not found: \(selector)"
        }
    }
}
