import AutoEdit
import EditTools
import Foundation
import TimelineCore

struct TemplateOptions {
    enum ParseError: Error, Equatable {
        case message(String)
        case help

        var message: String {
            switch self {
            case let .message(text): text
            case .help: ""
            }
        }
    }

    let template: EditTemplateKind
    let title: String
    let hostName: String
    let talkURL: URL?
    let assetURLs: [URL]
    let musicURL: URL?
    let targetDuration: RationalTime?
    let style: EditStyle
    let pacing: EditPacing
    let frameRate: RationalTime
    let typewriterTitle: Bool
    let tagline: String
    let subtitles: Bool
    let duckMusic: Bool
    let outputURL: URL
    let projectURL: URL
    let reportURL: URL

    private static let allowedFlags: Set<String> = [
        "--template", "--talk", "--assets", "--asset", "--music", "--title",
        "--host", "--duration", "--style", "--pacing", "--frame-rate",
        "--typewriter", "--tagline", "--subtitles", "--no-duck",
        "--output", "--project", "--report"
    ]

    init(arguments: [String]) throws {
        let values = try Parser.values(arguments)
        let unknown = Set(values.keys).subtracting(Self.allowedFlags)
        if let first = unknown.sorted().first {
            throw ParseError.message("未知参数 \(first)")
        }
        let templateRaw = try Parser.single(values, "--template") ?? "review"
        guard let template = EditTemplateKind(rawValue: templateRaw) else {
            throw ParseError.message("--template 只支持 review/vlog/tutorial/interview/promo")
        }
        self.template = template
        self.title = try Parser.single(values, "--title") ?? "新视频"
        self.hostName = try Parser.single(values, "--host") ?? ""
        if let talk = try Parser.single(values, "--talk") {
            self.talkURL = URL(fileURLWithPath: talk).standardizedFileURL
        } else {
            self.talkURL = nil
        }
        self.assetURLs = try Parser.assets(values)
        if let music = try Parser.single(values, "--music") {
            self.musicURL = URL(fileURLWithPath: music).standardizedFileURL
        } else {
            self.musicURL = nil
        }
        if let raw = try Parser.single(values, "--duration") {
            guard let seconds = Double(raw), seconds > 0, seconds <= 3600,
                  let duration = EditTime.time(seconds: seconds) else {
                throw ParseError.message("--duration 超出范围")
            }
            self.targetDuration = duration
        } else {
            self.targetDuration = nil
        }
        self.style = try Parser.style(values)
        self.pacing = try Parser.pacing(values)
        self.typewriterTitle = values["--typewriter"] != nil
        self.tagline = try Parser.single(values, "--tagline") ?? ""
        self.subtitles = values["--subtitles"] != nil
        self.duckMusic = values["--no-duck"] == nil
        self.frameRate = try Parser.frameRate(values)
        let outputs = try Parser.outputs(values)
        self.outputURL = outputs.output
        self.projectURL = outputs.project
        self.reportURL = outputs.report
    }
}

private enum Parser {
    static func values(_ arguments: [String]) throws -> [String: [String]] {
        var result: [String: [String]] = [:]
        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            if flag == "--help" || flag == "-h" {
                throw TemplateOptions.ParseError.help
            }
            if ["--typewriter", "--subtitles", "--no-duck"].contains(flag) {
                result[flag] = ["true"]
                index += 1
                continue
            }
            guard flag.hasPrefix("--") else {
                throw TemplateOptions.ParseError.message("未知参数 \(flag)")
            }
            guard index + 1 < arguments.count else {
                throw TemplateOptions.ParseError.message("\(flag) 缺少参数值")
            }
            result[flag, default: []].append(arguments[index + 1])
            index += 2
        }
        return result
    }

    static func single(
        _ values: [String: [String]],
        _ flag: String
    ) throws -> String? {
        guard let list = values[flag] else { return nil }
        guard list.count == 1, let value = list.first else {
            throw TemplateOptions.ParseError.message("\(flag) 只能出现一次")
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
            throw TemplateOptions.ParseError.message("\(flag) 超出范围")
        }
        return value
    }

    static func assets(_ values: [String: [String]]) throws -> [URL] {
        var paths = values["--asset"] ?? []
        for group in values["--assets"] ?? [] {
            paths.append(contentsOf: group.split(separator: ",").map(String.init))
        }
        guard !paths.isEmpty else {
            throw TemplateOptions.ParseError.message("缺少 --assets")
        }
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    static func frameRate(
        _ values: [String: [String]]
    ) throws -> RationalTime {
        let rate = try intValue(
            values,
            "--frame-rate",
            fallback: 30,
            range: 1...120
        )
        return try RationalTime(num: Int64(rate), den: 1)
    }

    static func style(_ values: [String: [String]]) throws -> EditStyle {
        let raw = try single(values, "--style") ?? EditStyle.energetic.rawValue
        guard let value = EditStyle(rawValue: raw) else {
            throw TemplateOptions.ParseError.message("--style 取值无效")
        }
        return value
    }

    static func pacing(_ values: [String: [String]]) throws -> EditPacing {
        let raw = try single(values, "--pacing") ?? EditPacing.fastCut.rawValue
        guard let value = EditPacing(rawValue: raw) else {
            throw TemplateOptions.ParseError.message("--pacing 取值无效")
        }
        return value
    }

    struct Outputs {
        let output: URL
        let project: URL
        let report: URL
    }

    static func outputs(_ values: [String: [String]]) throws -> Outputs {
        let output = standardized(
            try single(values, "--output").map(URL.init(fileURLWithPath:))
                ?? URL(fileURLWithPath: "template.mp4")
        )
        let base = output.deletingPathExtension()
        let defaultProject = base.appendingPathExtension("mnle")
        let defaultReport = base
            .deletingLastPathComponent()
            .appendingPathComponent(base.lastPathComponent + "-report.json")
        return Outputs(
            output: output,
            project: standardized(
                try single(values, "--project").map(URL.init(fileURLWithPath:))
                    ?? defaultProject
            ),
            report: standardized(
                try single(values, "--report").map(URL.init(fileURLWithPath:))
                    ?? defaultReport
            )
        )
    }

    static func standardized(_ url: URL) -> URL {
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
