import Foundation

/// P3 planner CLI: local theme retrieval or a cloud planner with the user's key.
@main
struct AgentCommand {
    @MainActor
    static func main() async {
        do {
            let options = try AgentOptions(arguments: CommandLine.arguments)
            let status: Int32
            if options.instruction != nil {
                status = try await AgentInstructionRunner.run(options)
            } else {
                status = try await AgentRunner.run(options)
            }
            exit(status)
        } catch let error as AgentOptions.ParseError {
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
            用法：nle-agent [--provider local|openai|anthropic|deepseek|gemini|custom|ollama] ...

              --provider <name>      默认 local（本地语义检索，无需 key）；ollama 默认连本机回环
              --instruction <text>   直接对现有工程下剪辑指令（需 --input）
              --input <mnle>         指令模式的输入工程
              --candidates <1-3>     同一指令生成多个候选并按评分排序
              --review-frames <n>    视觉复审抽帧数 0...8，默认 0
              --theme <text>         主题描述，默认「蓝色 科技感」
              --assets <a,b,...>     素材，逗号分隔；可重复 --asset
              --music <path>         可选背景音乐
              --duration <seconds>   目标时长，默认 15
              --style <name>         energetic | cinematic | vlog | documentary
              --pacing <name>        fastCut | moderate | slowBurn
              --model <name>         云端模型名，默认按厂商
              --base-url <url>       自定义 OpenAI 兼容端点
              --api-key-env <name>   读取 key 的环境变量，默认 NLE_LLM_API_KEY（ollama 可不需要）
              --search-api-key-env <name> 读取 DeepSeek 搜索 key 的环境变量，默认 DEEPSEEK_API_KEY（未设置时禁用 web_search）
              --storyboard-frames <n> 发给视觉模型的抽帧数 0...12，默认 6
              --frame-rate <n>       默认 30
              --title <name>         序列名
              --output <mp4>         默认 agent.mp4
              --project <mnle>       默认与成片同名
              --report <json>        默认 <成片名>-report.json

            云端 provider 的 key 只从环境变量读取，不写入仓库；App 里存 Keychain。
            Ollama 默认 http://localhost:11434/v1，无需 key；显式 --base-url 可指向其他兼容端点。
            """
        )
    }
}
