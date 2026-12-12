import AVFoundation
import Foundation
import RenderPipeline
import TimelineCore

/// Headless export command.
///
/// Two modes share the same render path as the app: wrap one input file in a
/// new project, or replay a saved `.mnle` document. The replay mode is what
/// makes speed, keyframes, and audio shaping verifiable outside the UI.
@main
struct ExportCommand {
    @MainActor
    static func main() async {
        do {
            let options = try CommandOptions(arguments: CommandLine.arguments)
            let result = try await run(options)
            print(
                "exported \(result.url.path) "
                    + "(\(result.width)x\(result.height), \(result.fileSize) bytes)"
            )
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    @MainActor
    private static func run(_ options: CommandOptions) async throws -> ExportResult {
        let settings = try options.preset.settings(
            outputURL: options.output,
            frameRate: options.frameRate
        )
        switch options.source {
        case let .project(projectURL):
            let loaded = try ProjectDocumentStore.load(from: projectURL)
            guard let sequence = loaded.document.project.sequences.first else {
                throw CommandError.emptyProject
            }
            let plan = try CompositionPlan.make(
                sequence: sequence,
                in: loaded.document.project
            )
            return try await SequenceExporter().export(
                plan: plan,
                assets: loaded.assets,
                settings: settings
            )
        case let .input(inputURL):
            return try await export(
                input: inputURL,
                settings: settings,
                frameRate: options.frameRate
            )
        }
    }

    @MainActor
    private static func export(
        input: URL,
        settings: ExportSettings,
        frameRate: RationalTime
    ) async throws -> ExportResult {
        let duration = try await mediaDuration(at: input)
        let assetID = AssetID()
        let sourceRange = try TimeRange(start: .zero, end: duration)
        let clip = try Clip(
            assetID: assetID,
            sourceRange: sourceRange,
            destRange: sourceRange
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Export", tracks: [track])
        let project = try Project(frameRate: frameRate, sequences: [sequence])
        let plan = try CompositionPlan.make(sequence: sequence)

        let result = try await SequenceExporter().export(
            plan: plan,
            assets: [assetID: input],
            settings: settings
        )

        let document = ProjectDocument(
            project: project,
            assetURLs: [assetID: input],
            durations: [assetID: duration]
        )
        let documentURL = settings.outputURL
            .deletingPathExtension()
            .appendingPathExtension(ProjectDocument.fileExtension)
        try ProjectDocumentStore.save(document, to: documentURL)
        return result
    }

    private static func mediaDuration(at url: URL) async throws -> RationalTime {
        let asset = AVURLAsset(url: url)
        let time = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(time)
        guard seconds.isFinite, seconds > 0 else {
            throw CommandError.unreadableDuration(url)
        }
        return try RationalTime(
            num: Int64((seconds * 600).rounded()),
            den: 600
        )
    }
}

struct CommandOptions {
    enum Source {
        case input(URL)
        case project(URL)
    }

    let source: Source
    let output: URL
    let preset: ExportPreset
    let frameRate: RationalTime

    init(arguments: [String]) throws {
        let raw = try Self.parseArguments(arguments)
        self.source = try Self.resolveSource(
            input: raw.input,
            project: raw.project
        )
        self.output = raw.output
            ?? URL(fileURLWithPath: "out.\(raw.preset.codec.fileExtension)")
        self.preset = raw.preset
        self.frameRate = raw.frameRate
    }

    private struct RawArguments {
        var input: URL?
        var project: URL?
        var output: URL?
        var preset = ExportPreset.youtube
        var frameRate = ExportPreset.defaultFrameRate
    }

    private static func parseArguments(
        _ arguments: [String]
    ) throws -> RawArguments {
        var raw = RawArguments()
        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            switch flag {
            case "--input":
                raw.input = try Self.url(for: flag, at: &index, in: arguments)
            case "--project":
                raw.project = try Self.url(for: flag, at: &index, in: arguments)
            case "--output":
                raw.output = try Self.url(for: flag, at: &index, in: arguments)
            case "--preset":
                let value = try Self.value(for: flag, at: &index, in: arguments)
                guard let preset = ExportPreset(rawValue: value) else {
                    throw CommandError.unknownPreset(value)
                }
                raw.preset = preset
            case "--fps":
                let value = try Self.value(for: flag, at: &index, in: arguments)
                guard let fps = Int64(value), fps > 0 else {
                    throw CommandError.invalidFrameRate
                }
                raw.frameRate = try RationalTime(num: fps, den: 1)
            default:
                throw CommandError.unknownFlag(flag)
            }
            index += 1
        }
        return raw
    }

    private static func resolveSource(
        input: URL?,
        project: URL?
    ) throws -> Source {
        switch (input, project) {
        case let (input?, nil):
            .input(input)
        case let (nil, project?):
            .project(project)
        case (nil, nil):
            throw CommandError.missingFlag("--input or --project")
        case (_?, _?):
            throw CommandError.conflictingSources
        }
    }

    private static func url(
        for flag: String,
        at index: inout Int,
        in arguments: [String]
    ) throws -> URL {
        URL(
            fileURLWithPath: try Self.value(
                for: flag,
                at: &index,
                in: arguments
            )
        )
    }

    private static func value(
        for flag: String,
        at index: inout Int,
        in arguments: [String]
    ) throws -> String {
        index += 1
        guard index < arguments.count else {
            throw CommandError.missingValue(flag)
        }
        return arguments[index]
    }
}

enum CommandError: Error, CustomStringConvertible {
    case missingFlag(String)
    case missingValue(String)
    case unknownFlag(String)
    case unknownPreset(String)
    case invalidFrameRate
    case unreadableDuration(URL)
    case conflictingSources
    case emptyProject

    var description: String {
        switch self {
        case let .missingFlag(flag):
            "missing required \(flag)"
        case let .missingValue(flag):
            "missing value after \(flag)"
        case let .unknownFlag(flag):
            "unknown flag \(flag)"
        case let .unknownPreset(value):
            "unknown preset \(value); try \(ExportPreset.allCases.map(\.rawValue).joined(separator: ", "))"
        case .invalidFrameRate:
            "--fps needs a positive integer"
        case let .unreadableDuration(url):
            "cannot read a positive duration from \(url.path)"
        case .conflictingSources:
            "use either --input or --project, not both"
        case .emptyProject:
            "the project document has no sequence"
        }
    }
}
