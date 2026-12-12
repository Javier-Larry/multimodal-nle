import AutoEdit
import EditTools
import Foundation
import TimelineCore

struct AutoCutOptions {
    enum ParseError: Error, Equatable {
        case message(String)
        case help

        var message: String {
            switch self {
            case let .message(text):
                text
            case .help:
                ""
            }
        }
    }

    struct Paths {
        let musicURL: URL
        let assetURLs: [URL]
        let outputURL: URL
        let projectURL: URL
        let reportURL: URL
    }

    struct Creative {
        let style: EditStyle
        let pacing: EditPacing
        let durationSeconds: Double
        let platform: EditPlatform
        let maxCandidates: Int
        let seed: UInt64
        let frameRate: RationalTime
        let mustIncludeNames: [String]
    }

    let musicURL: URL
    let assetURLs: [URL]
    let style: EditStyle
    let pacing: EditPacing
    let durationSeconds: Double
    let platform: EditPlatform
    let maxCandidates: Int
    let seed: UInt64
    let outputURL: URL
    let projectURL: URL
    let reportURL: URL
    let frameRate: RationalTime
    let mustIncludeNames: [String]

    init(arguments: [String]) throws {
        let values = try OptionParsing.values(arguments)
        let unknown = Set(values.keys).subtracting(OptionParsing.allowedFlags)
        if let first = unknown.sorted().first {
            throw ParseError.message("未知参数 \(first)")
        }
        let paths = try OptionParsing.paths(from: values)
        let creative = try OptionParsing.creative(from: values)

        self.musicURL = paths.musicURL
        self.assetURLs = paths.assetURLs
        self.outputURL = paths.outputURL
        self.projectURL = paths.projectURL
        self.reportURL = paths.reportURL
        self.style = creative.style
        self.pacing = creative.pacing
        self.durationSeconds = creative.durationSeconds
        self.platform = creative.platform
        self.maxCandidates = creative.maxCandidates
        self.seed = creative.seed
        self.frameRate = creative.frameRate
        self.mustIncludeNames = creative.mustIncludeNames
    }

    func makeBrief(
        musicAssetID: AssetID,
        mustInclude: [AssetID]
    ) throws -> CreativeBrief {
        guard let target = EditTime.time(
            seconds: durationSeconds,
            denominator: 1000
        ) else {
            throw ParseError.message("--duration 无法表示为时间")
        }
        return try CreativeBrief(
            title: "自动踩点混剪",
            style: style,
            pacing: pacing,
            musicAssetID: musicAssetID,
            targetDuration: target,
            platform: platform,
            mustInclude: mustInclude,
            maxCandidates: maxCandidates,
            seed: seed
        )
    }
}

struct OutputPaths {
    let output: URL
    let project: URL
    let report: URL
}

private struct NumericSettings {
    let durationSeconds: Double
    let seed: UInt64
    let frameRate: RationalTime
    let maxCandidates: Int
}

private enum OptionParsing {
    static let allowedFlags: Set<String> = [
        "--music", "--assets", "--asset", "--style", "--pacing",
        "--duration", "--platform", "--candidates", "--seed", "--must",
        "--frame-rate", "--output", "--project", "--report"
    ]

    static func values(
        _ arguments: [String]
    ) throws -> [String: [String]] {
        var values: [String: [String]] = [:]
        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            if flag == "--help" || flag == "-h" {
                throw AutoCutOptions.ParseError.help
            }
            guard flag.hasPrefix("--") else {
                throw AutoCutOptions.ParseError.message("未知参数 \(flag)")
            }
            guard index + 1 < arguments.count else {
                throw AutoCutOptions.ParseError.message("\(flag) 缺少参数值")
            }
            values[flag, default: []].append(arguments[index + 1])
            index += 2
        }
        return values
    }

    static func single(
        _ values: [String: [String]],
        _ flag: String
    ) throws -> String? {
        guard let list = values[flag] else { return nil }
        guard list.count == 1, let value = list.first else {
            throw AutoCutOptions.ParseError.message("\(flag) 只能出现一次")
        }
        return value
    }

    static func intValue(
        _ values: [String: [String]],
        _ flag: String,
        fallback: Int,
        range: ClosedRange<Int>
    ) throws -> Int {
        guard let raw = try single(values, flag) else { return fallback }
        guard let value = Int(raw), range.contains(value) else {
            throw AutoCutOptions.ParseError.message(
                "\(flag) 必须在 \(range.lowerBound)...\(range.upperBound)"
            )
        }
        return value
    }

    static func paths(
        from values: [String: [String]]
    ) throws -> AutoCutOptions.Paths {
        let inputs = try inputPaths(from: values)
        let outputs = try outputPaths(from: values)
        return AutoCutOptions.Paths(
            musicURL: inputs.music,
            assetURLs: inputs.assets,
            outputURL: outputs.output,
            projectURL: outputs.project,
            reportURL: outputs.report
        )
    }

    private static func inputPaths(
        from values: [String: [String]]
    ) throws -> (music: URL, assets: [URL]) {
        guard let music = try single(values, "--music") else {
            throw AutoCutOptions.ParseError.message("缺少 --music")
        }
        var assetPaths = values["--asset"] ?? []
        for group in values["--assets"] ?? [] {
            assetPaths.append(contentsOf: group.split(separator: ",").map(String.init))
        }
        guard !assetPaths.isEmpty else {
            throw AutoCutOptions.ParseError.message("缺少 --assets")
        }
        return (
            URL(fileURLWithPath: music).standardizedFileURL,
            assetPaths.map { URL(fileURLWithPath: $0).standardizedFileURL }
        )
    }

    private static func outputPaths(
        from values: [String: [String]]
    ) throws -> OutputPaths {
        let output = standardized(
            try single(values, "--output").map(URL.init(fileURLWithPath:))
                ?? URL(fileURLWithPath: "autocut.mp4")
        )
        let base = output.deletingPathExtension()
        let defaultProject = base.appendingPathExtension("mnle")
        let defaultReport = base
            .deletingLastPathComponent()
            .appendingPathComponent(base.lastPathComponent + "-report.json")
        let project = standardized(
            try single(values, "--project").map(URL.init(fileURLWithPath:))
                ?? defaultProject
        )
        let report = standardized(
            try single(values, "--report").map(URL.init(fileURLWithPath:))
                ?? defaultReport
        )
        return OutputPaths(output: output, project: project, report: report)
    }

    static func creative(
        from values: [String: [String]]
    ) throws -> AutoCutOptions.Creative {
        let styleRaw = try single(values, "--style")
            ?? EditStyle.energetic.rawValue
        guard let style = EditStyle(rawValue: styleRaw) else {
            throw AutoCutOptions.ParseError.message(
                "--style 只支持 energetic/cinematic/vlog/documentary"
            )
        }
        let pacingRaw = try single(values, "--pacing")
            ?? EditPacing.fastCut.rawValue
        guard let pacing = EditPacing(rawValue: pacingRaw) else {
            throw AutoCutOptions.ParseError.message(
                "--pacing 只支持 fastCut/moderate/slowBurn"
            )
        }
        let platformRaw = try single(values, "--platform")
            ?? EditPlatform.horizontal16x9.rawValue
        guard let platform = EditPlatform(rawValue: platformRaw) else {
            throw AutoCutOptions.ParseError.message(
                "--platform 只支持 horizontal16x9/vertical9x16/square1x1"
            )
        }
        let numeric = try numericSettings(from: values)
        return AutoCutOptions.Creative(
            style: style,
            pacing: pacing,
            durationSeconds: numeric.durationSeconds,
            platform: platform,
            maxCandidates: numeric.maxCandidates,
            seed: numeric.seed,
            frameRate: numeric.frameRate,
            mustIncludeNames: values["--must"] ?? []
        )
    }

    private static func numericSettings(
        from values: [String: [String]]
    ) throws -> NumericSettings {
        let duration: Double
        if let raw = try single(values, "--duration") {
            guard let value = Double(raw), value > 0, value <= 600 else {
                throw AutoCutOptions.ParseError.message(
                    "--duration 必须是 0...600 的秒数"
                )
            }
            duration = value
        } else {
            duration = 15
        }
        let seed: UInt64
        if let raw = try single(values, "--seed") {
            guard let value = UInt64(raw) else {
                throw AutoCutOptions.ParseError.message("--seed 必须是非负整数")
            }
            seed = value
        } else {
            seed = 42
        }
        let frameRate = try RationalTime(
            num: Int64(try intValue(
                values,
                "--frame-rate",
                fallback: 30,
                range: 1...120
            )),
            den: 1
        )
        return NumericSettings(
            durationSeconds: duration,
            seed: seed,
            frameRate: frameRate,
            maxCandidates: try intValue(
                values,
                "--candidates",
                fallback: 4,
                range: 1...8
            )
        )
    }

    private static func standardized(_ url: URL) -> URL {
        if url.path.hasPrefix("/") {
            return url.standardizedFileURL
        }
        return URL(
            fileURLWithPath: FileManager.default.currentDirectoryPath
        )
        .appendingPathComponent(url.path)
        .standardizedFileURL
    }
}
