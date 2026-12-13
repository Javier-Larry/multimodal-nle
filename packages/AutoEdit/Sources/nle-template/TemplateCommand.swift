import Foundation

/// Template CLI: review or vlog first cut from existing footage.
@main
struct TemplateCommand {
    @MainActor
    static func main() async {
        do {
            let options = try TemplateOptions(arguments: CommandLine.arguments)
            let status = try await TemplateRunner.run(options)
            exit(status)
        } catch let error as TemplateOptions.ParseError {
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
            用法：nle-template --template review|vlog --assets <素材...> [选项]

              --template <name>     review（口播测评）或 vlog（卡点混剪）
              --talk <path>         review 的口播素材
              --assets <a,b,...>    照片和视频，逗号分隔；可重复 --asset
              --music <path>        vlog 背景音乐（review 可选）
              --title <name>        片头标题
              --host <name>         测评主播名字条
              --duration <seconds>  目标时长；review 默认用完整口播
              --style <name>        energetic | cinematic | vlog | documentary
              --pacing <name>       fastCut | moderate | slowBurn
              --frame-rate <n>      默认 30
              --typewriter          标题逐字出现
              --output <mp4>        默认 template.mp4
              --project <mnle>      默认与成片同名
              --report <json>       默认 <成片名>-report.json
            """
        )
    }
}
