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
    let instruction: String?
    let inputURL: URL?
    let candidates: Int
    let reviewFrames: Int
    let provider: LLMProviderKind
    let model: String
    let baseURL: String
    let apiKeyEnv: String
    let searchAPIKeyEnv: String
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
        "--provider", "--model", "--base-url", "--api-key-env", "--search-api-key-env",
        "--theme",
        "--assets", "--music", "--duration", "--style", "--pacing",
        "--frame-rate", "--storyboard-frames", "--title", "--instruction",
        "--input", "--candidates", "--review-frames",
        "--output", "--project", "--report"
    ]

    init(arguments: [String]) throws {
        let values = try OptionParsing.values(arguments)
        let unknown = Set(values.keys).subtracting(Self.allowedFlags)
        if let first = unknown.sorted().first {
            throw ParseError.message("未知参数 \(first)")
        }
        let provider = try OptionParsing.provider(values)
        let editMode = try OptionParsing.editMode(values)
        let planner = try OptionParsing.planner(values, provider: provider)
        let cut = try OptionParsing.cut(values)
        self.instruction = editMode.instruction
        self.inputURL = editMode.inputURL
        self.candidates = editMode.candidates
        self.reviewFrames = editMode.reviewFrames
        self.title = planner.title
        self.theme = planner.theme
        self.provider = provider
        self.model = planner.model
        self.baseURL = planner.baseURL
        self.apiKeyEnv = planner.apiKeyEnv
        self.searchAPIKeyEnv = try OptionParsing.single(
            values,
            "--search-api-key-env"
        ) ?? "DEEPSEEK_API_KEY"
        let assets = try OptionParsing.assets(values)
        if editMode.instruction == nil, assets.isEmpty {
            throw ParseError.message("缺少 --assets")
        }
        self.assetURLs = assets
        self.musicURL = try OptionParsing.single(values, "--music").map {
            URL(fileURLWithPath: $0).standardizedFileURL
        }
        self.targetDuration = cut.duration
        self.style = cut.style
        self.pacing = cut.pacing
        self.frameRate = cut.frameRate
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
        return paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    struct PlannerOptions {
        let title: String
        let theme: String
        let model: String
        let baseURL: String
        let apiKeyEnv: String
    }

    static func planner(
        _ values: [String: [String]],
        provider: LLMProviderKind
    ) throws -> PlannerOptions {
        PlannerOptions(
            title: try single(values, "--title") ?? "主题混剪",
            theme: try single(values, "--theme") ?? "蓝色 科技感",
            model: try single(values, "--model") ?? provider.defaultModel,
            baseURL: try single(values, "--base-url") ?? provider.defaultBaseURL,
            apiKeyEnv: try single(values, "--api-key-env") ?? "NLE_LLM_API_KEY"
        )
    }

    struct CutOptions {
        let duration: RationalTime
        let style: EditStyle
        let pacing: EditPacing
        let frameRate: RationalTime
    }

    static func cut(_ values: [String: [String]]) throws -> CutOptions {
        let seconds = try doubleValue(
            values,
            "--duration",
            fallback: 15,
            range: 0.5...600
        )
        guard let duration = EditTime.time(seconds: seconds, denominator: 1000) else {
            throw AgentOptions.ParseError.message("--duration 无法表示为时间")
        }
        let fps = try RationalTime(
            num: Int64(try intValue(values, "--frame-rate", fallback: 30, range: 1...120)),
            den: 1
        )
        return CutOptions(
            duration: duration,
            style: try style(values),
            pacing: try pacing(values),
            frameRate: fps
        )
    }

    struct EditMode {
        let instruction: String?
        let inputURL: URL?
        let candidates: Int
        let reviewFrames: Int
    }

    static func editMode(_ values: [String: [String]]) throws -> EditMode {
        let instruction = try single(values, "--instruction")
        let inputURL = try single(values, "--input").map {
            standardized(URL(fileURLWithPath: $0))
        }
        if instruction != nil, inputURL == nil {
            throw AgentOptions.ParseError.message("--instruction 需要 --input <工程.mnle>")
        }
        return EditMode(
            instruction: instruction,
            inputURL: inputURL,
            candidates: try intValue(values, "--candidates", fallback: 1, range: 1...3),
            reviewFrames: try intValue(values, "--review-frames", fallback: 0, range: 0...8)
        )
    }

    static func provider(_ values: [String: [String]]) throws -> LLMProviderKind {
        let raw = try single(values, "--provider") ?? LLMProviderKind.local.rawValue
        guard let provider = LLMProviderKind(rawValue: raw) else {
            throw AgentOptions.ParseError.message(
                "--provider 只支持 local/openai/anthropic/deepseek/gemini/custom/ollama"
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
