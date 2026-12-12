import AutoEdit
import EditTools
import Foundation
import TimelineCore

struct NarrativeOptions {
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
    let talkURL: URL
    let brollURLs: [URL]
    let targetDuration: RationalTime?
    let frameRate: RationalTime
    let outputURL: URL
    let projectURL: URL
    let reportURL: URL

    private static let allowedFlags: Set<String> = [
        "--talk", "--broll", "--duration", "--title",
        "--output", "--project", "--report", "--frame-rate"
    ]

    init(arguments: [String]) throws {
        let values = try Self.values(arguments)
        let unknown = Set(values.keys).subtracting(Self.allowedFlags)
        if let first = unknown.sorted().first {
            throw ParseError.message("未知参数 \(first)")
        }
        guard let talk = try Self.single(values, "--talk") else {
            throw ParseError.message("缺少 --talk")
        }
        var broll: [String] = []
        for group in values["--broll"] ?? [] {
            broll.append(contentsOf: group.split(separator: ",").map(String.init))
        }
        guard !broll.isEmpty else {
            throw ParseError.message("缺少 --broll")
        }
        let frameRateValue = try Self.intValue(
            values,
            "--frame-rate",
            fallback: 30,
            range: 1...120
        )
        self.title = try Self.single(values, "--title") ?? "口播自动粗剪"
        self.talkURL = URL(fileURLWithPath: talk).standardizedFileURL
        self.brollURLs = broll.map {
            URL(fileURLWithPath: $0).standardizedFileURL
        }
        self.frameRate = try RationalTime(num: Int64(frameRateValue), den: 1)
        if let raw = try Self.single(values, "--duration") {
            guard let seconds = Double(raw), seconds > 0, seconds <= 3600 else {
                throw ParseError.message("--duration 必须是 0...3600 的秒数")
            }
            guard let duration = EditTime.time(seconds: seconds) else {
                throw ParseError.message("--duration 无法表示为时间")
            }
            self.targetDuration = duration
        } else {
            self.targetDuration = nil
        }
        let outputs = try Self.outputURLs(from: values)
        self.outputURL = outputs.output
        self.projectURL = outputs.project
        self.reportURL = outputs.report
    }

    private struct OutputURLs {
        let output: URL
        let project: URL
        let report: URL
    }

    private static func outputURLs(
        from values: [String: [String]]
    ) throws -> OutputURLs {
        let output = standardized(
            try single(values, "--output").map(URL.init(fileURLWithPath:))
                ?? URL(fileURLWithPath: "narrative.mp4")
        )
        let base = output.deletingPathExtension()
        let defaultProject = base.appendingPathExtension("mnle")
        let defaultReport = base
            .deletingLastPathComponent()
            .appendingPathComponent(base.lastPathComponent + "-report.json")
        return OutputURLs(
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

    private static func values(
        _ arguments: [String]
    ) throws -> [String: [String]] {
        var values: [String: [String]] = [:]
        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            if flag == "--help" || flag == "-h" {
                throw ParseError.help
            }
            guard flag.hasPrefix("--") else {
                throw ParseError.message("未知参数 \(flag)")
            }
            guard index + 1 < arguments.count else {
                throw ParseError.message("\(flag) 缺少参数值")
            }
            values[flag, default: []].append(arguments[index + 1])
            index += 2
        }
        return values
    }

    private static func single(
        _ values: [String: [String]],
        _ flag: String
    ) throws -> String? {
        guard let list = values[flag] else { return nil }
        guard list.count == 1, let value = list.first else {
            throw ParseError.message("\(flag) 只能出现一次")
        }
        return value
    }

    private static func intValue(
        _ values: [String: [String]],
        _ flag: String,
        fallback: Int,
        range: ClosedRange<Int>
    ) throws -> Int {
        guard let raw = try single(values, flag) else { return fallback }
        guard let value = Int(raw), range.contains(value) else {
            throw ParseError.message(
                "\(flag) 必须在 \(range.lowerBound)...\(range.upperBound)"
            )
        }
        return value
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
