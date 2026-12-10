import EditTools
import Foundation
import TimelineCore

/// Headless tool smoke command.
///
/// Applies one call or one plan to a plain L1 project JSON file and prints the
/// structured tool result. It exists so the agent-facing protocol can be
/// exercised before the MCP/HTTP transport lands.
@main
struct ToolsCommand {
    static func main() {
        do {
            let options = try CommandOptions(arguments: CommandLine.arguments)
            let projectData = try Data(contentsOf: options.projectURL)
            let project = try JSONDecoder().decode(Project.self, from: projectData)
            var engine = ToolEngine(project: project)
            let requestData = try Data(contentsOf: options.requestURL)
            let result = options.isPlan
                ? engine.apply(planJSON: requestData)
                : engine.apply(callJSON: requestData)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let output = try encoder.encode(result)
            if let text = String(data: output, encoding: .utf8) {
                print(text)
            }
            guard result.isOK else {
                exit(1)
            }
            if let outputURL = options.outputURL {
                let updated = try encoder.encode(engine.project)
                try updated.write(to: outputURL, options: .atomic)
            }
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }
}

private struct CommandOptions {
    let projectURL: URL
    let requestURL: URL
    let outputURL: URL?
    let isPlan: Bool

    init(arguments: [String]) throws {
        var project: String?
        var call: String?
        var plan: String?
        var output: String?
        var index = 1
        while index < arguments.count {
            let flag = arguments[index]
            index += 1
            guard index < arguments.count else {
                throw CommandError.missingValue(flag)
            }
            let value = arguments[index]
            index += 1
            switch flag {
            case "--project":
                project = value
            case "--call":
                call = value
            case "--plan":
                plan = value
            case "--output":
                output = value
            default:
                throw CommandError.unknownFlag(flag)
            }
        }
        guard let project else {
            throw CommandError.missingFlag("--project")
        }
        guard (call == nil) != (plan == nil), let request = call ?? plan else {
            throw CommandError.missingFlag("--call or --plan (exactly one)")
        }
        self.projectURL = URL(fileURLWithPath: project)
        self.requestURL = URL(fileURLWithPath: request)
        self.outputURL = output.map { URL(fileURLWithPath: $0) }
        self.isPlan = plan != nil
    }
}

private enum CommandError: Error, CustomStringConvertible {
    case missingFlag(String)
    case missingValue(String)
    case unknownFlag(String)

    var description: String {
        switch self {
        case let .missingFlag(flag):
            "missing required \(flag)"
        case let .missingValue(flag):
            "missing value after \(flag)"
        case let .unknownFlag(flag):
            "unknown flag \(flag); use --project, --call, --plan, --output"
        }
    }
}
