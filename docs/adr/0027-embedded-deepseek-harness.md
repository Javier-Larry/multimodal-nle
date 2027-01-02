# ADR 0027 — AI 页改为内嵌 DeepSeek Harness，时间线工具经 MCP 桥接

状态：已接受（取代 ADR 0026 的运行时与 AI 页形态）
日期：2027-01-02

## 背景

ADR 0026 用 vendored Swarm 内循环实现了单代理单会话，但仍由本仓库自己维护
工具循环、审批/提问卡片、候选快照和上下文压缩。用户希望直接使用更完整的
DeepSeek Harness（会话、审批、上下文压缩、终端/联网工具、桌面与 Web 工作区），
同时让 Harness 继续操作本应用的真实时间线，而不是另起一个外置编辑器。

## 决策

1. **AI 页只承载 DeepSeek Harness 的 Web 工作区**。`DSHWebController` 在首次进入
   AI 页时启动本地 `dsh web --patch … --host 127.0.0.1 --no-open --port 0`，
   从标准输出解析带一次性 token 的 loopback URL 并加载进 `WKWebView`。
   `DSHWebController` 由 `TimelineDemoView` 持有，切到剪辑/音频/调色/交付页只
   隐藏网页，不停止进程或会话。控制器用非持久网站数据存储，`DSH_HOME` 指向
   `~/Library/Application Support/MultimodalNLE/DSH`；把 Keychain 读出的
   DeepSeek key 通过 `DEEPSEEK_API_KEY` 环境变量传给该子进程。
2. **时间线能力用私有 MCP 桥暴露**。`DSHWebController` 启动
   `AgentToolBridgeServer`（Unix socket `/tmp/multimodal-nle-tools-<uid>.sock`，
   权限 0600），生成 DSH patch YAML 注入 `@deepseek-ai/dsh-mcp-client`，
   stdio 命令为随包构建的单文件 `nle-mcp`。`nle-mcp` 只做 JSON-RPC ↔ socket
   转发：`initialize` 返回服务器说明，`tools/list`/`tools/call` 转发到正在运行
   的 App；`timeline_version` 每次编辑递增，过期版本仍返回结构化
   `version_conflict`。桥接覆盖全部 44 个工具：29 个纯时间线工具、13 个
   `MediaTools` 媒体工具与 2 个 host 工具（`terminal`/`web_search`）。
   MediaTools 由 App 的 `MediaToolEngine` 执行并沿用同一个 `timeline_version`；
   host 工具的 `terminal` 只能写入当前工程目录沙箱，`web_search` 经 agent
   sidecar 调用 DeepSeek Search API。联网工具在 AI 页头部有显式开关
   （默认关闭），关闭时调用返回结构化错误，不执行真实联网。
3. **工具执行仍由 `EditTools.ToolEngine` 权威驱动**。`NLEToolBridge.handle` 在
   当前 `Project` 上执行一次原子工具调用（媒体工具走 `MediaToolEngine`）；
   成功的变更通过
   `TimelineDemoModel+ToolBridge` 写入 `project`、压入一次 undo 快照、递增
   `bridgeTimelineVersion` 并激活当前序列。每个工具调用会立即反映到实时时间线，
   同时立即保存：已另存工程时写入原 `.mnle` 文件，未另存时写入自动保存副本并
   更新恢复视图；可以在应用内撤销。Harness 的对话/审批由其自身界面负责。
4. **AI 页只保留剪辑相关界面**。DSH patch 禁用插件管理、文件/终端/浏览器/
   文档侧栏、代码查看、任务/日程/目标与 agent-team 等非剪辑插件；`ui-workspace`
   插件提供聊天依赖的 `uiWorkspace`/`uiConversation` 服务不能禁用，因此通过
   注入样式隐藏侧栏“工作区”标题与工作区行，保留会话列表、聊天和审批；同时
   自动跳过 Harness 预览版引导。
5. **本地打包内嵌 DSH 与 helper**。`tools/package-app.sh` 将
   `@deepseek-ai/dsh@0.4.0-rc.2` 运行时（`node_modules`）和兼容的 Node 二进制
   复制进 `Contents/Resources/DSH`，构建 `nle-mcp` 到 `Contents/Resources/nle-mcp`；
   需求的 Node 版本为 `^24.22.3` 或 `>=26.13.1`。上游 Node 带 hardened runtime
   且启用 library validation，无法加载 ad-hoc 签名的原生 `.node` 插件，因此复制后
   用含 `allow-jit`/`allow-unsigned-executable-memory`/`disable-library-validation`
   的 entitlements 临时重签；App 本身只做 ad-hoc 签名且不使用 `--deep`，避免覆盖
   Node 的 entitlement。此包是本机开发包，未签名/未公证，不随源码发布。
6. **Swarm 代理保留为未启用的库代码**。`vendor/Swarm`、`vendor/swift-log`、
   `SwarmEditAgent*` 与 `TimelineDemoModel+SwarmAgent`、旧的候选/审批 UI 代码仍
   编译并由测试覆盖，但 App 的 AI 页不再实例化或展示它们；ADR 0026 的运行时决策
   被本 ADR 取代，工具/字幕/gate 的库层决策继续有效。

## 后果

- 正面：AI 页获得 Harness 自己的会话、流式、审批、上下文管理与网页工作区；
  用户切换剪辑页面不会中断 Harness 会话；所有时间线修改仍经版本化 typed tools、
  原子事务与 undo。
- 成本：App 体积增加 Node + DSH `node_modules`（约数百 MB）；需要兼容 Node 版本
  构建；本地 `.app` 仍依赖外部 `tools/.cache/dsh-npm-probe` 的 npm 安装来打包。
- 风险：旧 Swarm 路径的 `ask_user`/host 审批卡片、候选 gate 报告与
  `AgentRunHistoryStore` 不参与 DSH 流程；host 工具由 AI 页开关控制，未复用旧的
  逐次审批卡片。真实 DeepSeek 联网生成在本环境没有 key，未做 live smoke；已用
  `NLE_TEST_DSH=1` 冒烟验证真实 DSH 子进程、tokenized loopback 页面与 MCP helper
  启动及隐藏工作区后的 DOM 可见性，用桩覆盖桥接/撤销/版本冲突/自动保存。
- 已知工具 schema 缺口仍在：`insert_text_clip` 无位置参数，`set_clip_text` 省略
  样式字段会回退默认值；需要单独 ADR 与 schema 变更。

## 备选方案

- 继续扩展 Swarm 自研内循环：与 Harness 已有能力重复，维护成本高；被本决定取代。
- 在 App 外独立运行 Harness 并通过 HTTP 桥接：需要额外端点和端口管理，无法自然
  嵌入现有 AI 页；不采用。
- 只暴露 29 个纯时间线工具：媒体感知与联网下载/搜索能力不可用，用户明确要求
  44 个工具都可被 Harness 调用；已改为全部桥接并保留联网开关与目录沙箱。
