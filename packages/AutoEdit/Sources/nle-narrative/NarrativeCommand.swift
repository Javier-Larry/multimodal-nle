import Foundation

/// Headless narrative auto-cut: transcription, filler/pause removal, B-roll
/// retrieval, export, and probe.
@main
struct NarrativeCommand {
    @MainActor
    static func main() async {
        do {
            let options = try NarrativeOptions(arguments: CommandLine.arguments)
            let status = try await NarrativeRunner.run(options)
            exit(status)
        } catch let error as NarrativeOptions.ParseError {
            if case .help = error {
                printUsage()
                return
            }
            FileHandle.standardError.write(Data("error: \(error.message)\n".utf8))
            printUsage()
            exit(1)
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func printUsage() {
        print(
            """
            用法：nle-narrative --talk <口播> --broll <素材1,素材2,...> [选项]

              --talk <path>         带人声的口播素材（必需）
              --broll <a,b,...>     画面素材，逗号分隔；可重复 --broll
              --duration <seconds>  目标时长，默认使用全部有效口播
              --title <name>        序列名，默认「口播自动粗剪」
              --frame-rate <n>      帧率，默认 30
              --output <mp4>        成片路径，默认 narrative.mp4
              --project <mnle>      工程路径，默认与成片同名
              --report <json>       评分报告路径，默认 <成片名>-report.json
            """
        )
    }
}
