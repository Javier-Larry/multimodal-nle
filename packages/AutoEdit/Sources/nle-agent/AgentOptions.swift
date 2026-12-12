import AutoEdit
import EditTools
import Foundation
import TimelineCore

struct AgentOptions {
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

    let title: String
    let theme: String
    let provider: LLMProviderKind
    let model: String
    let baseURL: String
    let apiKeyEnv: String
    let assetURLs: [URL]
    let musicURL: URL?
    let targetDuration: RationalTime
    let style: EditStyle
    let pacing: EditPacing
    let frameRate: RationalTime
    let storyboardFrames: Int
    let outputURL: URL
    let projectURL: URL
    let reportURL: URL

    private static let allowedFlags: Set<String> = [
        "--provider", "--model", "--base-url", "--api-key-env", "--theme",
        "--assets", "--music", "--duration", "--style", "--pacing",
        "--frame-rate", "--storyboard-frames", "--title",
        "--output", "--project", "--report"
    ]

    init(arguments: [String]) throws {
        let values = try OptionParsing.values(arguments)
        let unknown = Set(values.keys).subtracting(Self.allowedFlags)
        if let first = unknown.sorted().first {
            throw ParseError.message("未知参数 \(first)")
        }
        let provider = try OptionParsing.provider(values)
        self.title = try OptionParsing.single(values, "--title") ?? "主题混剪"
        self.theme = try OptionParsing.single(values, "--theme") ?? "蓝色 科技感"
        self.provider = provider
        self.model = try OptionParsing.single(values, "--model") ?? provider.defaultModel
        self.baseURL = try OptionParsing.single(values, "--base-url") ?? provider.defaultBaseURL
        self.apiKeyEnv = try OptionParsing.single(values, "--api-key-env") ?? "NLE_LLM_API_KEY"
        let assets = try OptionParsing.assets(values)
        self.assetURLs = assets
        if let music = try OptionParsing.single(values, "--music") {
            self.musicURL = URL(fileURLWithPath: music).standardizedFileURL
        } else {
            self.musicURL = nil
        }
        let duration = try OptionParsing.doubleValue(
            values,
            "--duration",
            fallback: 15,
            range: 0.5...600
        )
        guard let target = EditTime.time(seconds: duration, denominator: 1000) else {
            throw ParseError.message("--duration 无法表示为时间")
        }
        self.targetDuration = target
        self.style = try OptionParsing.style(values)
        self.pacing = try OptionParsing.pacing(values)
        self.frameRate = try RationalTime(
            num: Int64(try OptionParsing.intValue(
                values,
                "--frame-rate",
                fallback: 30,
                range: 1...120
            )),
            den: 1
        )
        self.storyboardFrames = try OptionParsing.intValue(
            values,
            "--storyboard-frames",
            fallback: 6,
            range: 0...12
        )
        let outputs = try OptionParsing.outputs(values)
        self.outputURL = outputs.output
        self.projectURL = outputs.project
        self.reportURL = outputs.report
    }
}

private enum OptionParsing {
    static func values(_ arguments: [String]) throws -> [String: [String]] {
        var values: [String: [String]] = [:]
        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            if flag == "--help" || flag == "-h" {
                throw AgentOptions.ParseError.help
            }
            guard flag.hasPrefix("--") else {
                throw AgentOptions.ParseError.message("未知参数 \(flag)")
            }
            guard index + 1 < arguments.count else {
                throw AgentOptions.ParseError.message("\(flag) 缺少参数值")
            }
            values[flag, default: []].append(arguments[index + 1])
            index += 2
        }
        return values
    }

    static func single(_ values: [String: [String]], _ flag: String) throws -> String? {
        guard let list = values[flag] else { return nil }
        guard list.count == 1, let value = list.first else {
            throw AgentOptions.ParseError.message("\(flag) 只能出现一次")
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
            throw AgentOptions.ParseError.message(
                "\(flag) 必须在 \(range.lowerBound)...\(range.upperBound)"
            )
        }
        return value
    }

    static func doubleValue(
        _ values: [String: [String]],
        _ flag: String,
        fallback: Double,
        range: ClosedRange<Double>
    ) throws -> Double {
        guard let raw = try single(values, flag) else { return fallback }
        guard let value = Double(raw), range.contains(value) else {
            throw AgentOptions.ParseError.message("\(flag) 超出范围")
        }
        return value
    }

    static func assets(_ values: [String: [String]]) throws -> [URL] {
        var paths = values["--asset"] ?? []
        for group in values["--assets"] ?? [] {
            paths.append(contentsOf: group.split(separator: ",").map(String.init))
        }
        guard !paths.isEmpty else {
            throw AgentOptions.ParseError.message("缺少 --assets")
        }
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    static func provider(_ values: [String: [String]]) throws -> LLMProviderKind {
        let raw = try single(values, "--provider") ?? LLMProviderKind.local.rawValue
        guard let provider = LLMProviderKind(rawValue: raw) else {
            throw AgentOptions.ParseError.message(
                "--provider 只支持 local/openai/anthropic/deepseek/gemini/custom"
            )
        }
        return provider
    }

    static func style(_ values: [String: [String]]) throws -> EditStyle {
        let raw = try single(values, "--style") ?? EditStyle.energetic.rawValue
        guard let value = EditStyle(rawValue: raw) else {
            throw AgentOptions.ParseError.message("--style 取值无效")
        }
        return value
    }

    static func pacing(_ values: [String: [String]]) throws -> EditPacing {
        let raw = try single(values, "--pacing") ?? EditPacing.fastCut.rawValue
        guard let value = EditPacing(rawValue: raw) else {
            throw AgentOptions.ParseError.message("--pacing 取值无效")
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
                ?? URL(fileURLWithPath: "agent.mp4")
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
