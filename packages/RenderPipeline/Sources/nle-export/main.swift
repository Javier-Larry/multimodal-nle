import AVFoundation
import Foundation
import RenderPipeline
import TimelineCore

/// Headless smoke command for M4: one input clip in, one exported file plus a
/// `.mnle` document out. UI and agent calls will use the same library APIs.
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
        let duration = try await mediaDuration(at: options.input)
        let assetID = AssetID()
        let sourceRange = try TimeRange(start: .zero, end: duration)
        let clip = try Clip(
            assetID: assetID,
            sourceRange: sourceRange,
            destRange: sourceRange
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Export", tracks: [track])
        let project = try Project(frameRate: options.frameRate, sequences: [sequence])
        let plan = try CompositionPlan.make(sequence: sequence)
        let settings = try options.preset.settings(
            outputURL: options.output,
            frameRate: options.frameRate
        )

        let result = try await SequenceExporter().export(
            plan: plan,
            assets: [assetID: options.input],
            settings: settings
        )

        let document = ProjectDocument(
            project: project,
            assetURLs: [assetID: options.input],
            durations: [assetID: duration]
        )
        let documentURL = options.output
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
    let input: URL
    let output: URL
    let preset: ExportPreset
    let frameRate: RationalTime

    init(arguments: [String]) throws {
        var input: URL?
        var output: URL?
        var preset = ExportPreset.youtube
        var frameRate = ExportPreset.defaultFrameRate
        var index = 1

        while index < arguments.count {
            let flag = arguments[index]
            switch flag {
            case "--input":
                input = URL(
                    fileURLWithPath: try Self.value(
                        for: flag,
                        at: &index,
                        in: arguments
                    )
                )
            case "--output":
                output = URL(
                    fileURLWithPath: try Self.value(
                        for: flag,
                        at: &index,
                        in: arguments
                    )
                )
            case "--preset":
                let raw = try Self.value(for: flag, at: &index, in: arguments)
                guard let value = ExportPreset(rawValue: raw) else {
                    throw CommandError.unknownPreset(raw)
                }
                preset = value
            case "--fps":
                let raw = try Self.value(for: flag, at: &index, in: arguments)
                guard let value = Int64(raw), value > 0 else {
                    throw CommandError.invalidFrameRate
                }
                frameRate = try RationalTime(num: value, den: 1)
            default:
                throw CommandError.unknownFlag(flag)
            }
            index += 1
        }

        guard let input else {
            throw CommandError.missingFlag("--input")
        }
        self.input = input
        self.output = output
            ?? URL(fileURLWithPath: "out.\(preset.codec.fileExtension)")
        self.preset = preset
        self.frameRate = frameRate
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
        }
    }
}
