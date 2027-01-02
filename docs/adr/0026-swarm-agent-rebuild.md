# ADR 0026 — 用 Swarm 内循环重做单一 AI 剪辑代理

状态：已被 ADR 0027 部分取代（运行时与 AI 页形态；库层工具/字幕/gate 决策继续有效）
日期：2026-12-28

## 背景

2026-12-27 的 AI 页把同一个能力拆成四种模式（模板、自由主题、剪辑指令、
主题成片），每条路径各自调用 sidecar 的 `plan`/`turn` 或旧 `EditAgent`
循环，并各自带一套硬校验。实际使用时暴露出一组共同问题：

- 校验太多且分散：字幕阅读时长、精确时长求和、关键帧浮点取舍等任何一条
  失败都会让整次生成报错（`AgentClientError error 2`、`TimelineModelError
  error 13`），用户连续失败五次。
- 主题成片只会“按素材顺序 + 套字幕”：不会理解“排序、下载 .cube 二级调色、
  改字幕样式”这类多步意图；提示词本身还被当成字幕文本，字幕是居中白字黑条，
  挡住画面，也没有字体/字号控制。
- 模式选择让用户先替代理做决定；同一个会话不能在“先问你一个问题”和
  “直接开剪”之间自然切换。

调研了用户提到的三个方向：

- **Swarm**（`christopherkarani/Swarm`，0.6.6）：结构最完整、与现有工具层解耦，
  可自带 `FunctionTool`/`InferenceProvider`/会话；内循环、流式事件、重试、
  超时和上下文管理都是现成的。
- **adventurers-harness**：Propose → Gate → Certify 思路与本仓库的确定性
  gate 一致，但它不是可直接接入现有 Swift 工程的包，借鉴其 gate/证据思想。
- **swift-harness**：依赖 Apple FoundationModels（端侧模型），不符合我们
  cloud-first、DeepSeek-only 的产品铁律，不采用。

## 决策

1. **AI 页只有一个代理、一个输入框、一个会话**。删除模板/自由主题/剪辑指令/
   主题成片模式与 Only Cut 选择器、模板预设面板、主题成片面板及对应的 AppUI
   模型代码。底层 `TemplatePlanner`/`ThemeReelComposer`/`EditAgent` 等编译与
   工具资产保留，供 CLI 与测试使用。
2. **运行时采用 vendored Swarm 0.6.6 lean 核心**：`vendor/Swarm`（单一
   `Swarm` 产品目标，去掉需要 macOS 27 SDK、编译插件与远程拉取的模块）
   + `vendor/swift-log` 1.18.0。`packages/AutoEdit` 通过本地路径依赖
   `Swarm`。补丁与裁剪理由记录在 `vendor/Swarm/Package.swift` 顶部注释。
   这是对“禁止新增第三方依赖”的显式例外，已同步 AGENTS 与 ADR。
3. **工具的权威面仍是 `EditTools` 的 typed tools + `ToolEngine`**。Swarm
   只负责模型调用、工具循环、流式与会话；每个工具调用仍走现有的原子事务、
   `expected_timeline_version` 与结构化错误，时间线引擎确定性执行。
4. **人在环由我们自己的 `SwarmAgentResponder` 实现**：`ask_user` 与联网工具
   （`terminal`/`web_search`）审批在工具执行器里 `await` UI 的
   `CheckedContinuation`。Swarm lean 核心没有公开的审批 API，因此不把
   `ToolExecutionSemantics` 当作门禁；审批阻断发生在真正的执行前，拒绝时
   返回结构化 `user_denied`，工具不运行。联网工具必须由用户打开开关，且
   每次调用单独批准；未开启时根本不暴露给模型。
5. **Gate 是确定性的**：每段模型输出后用 `StructuralEvaluator` 检查，发现
   问题且有修复轮次时把问题反馈给模型继续修；最终结果无论是否通过 gate 都
   作为候选展示，必须用户点“应用并查看/仅应用”才写入时间线，应用前展示发现
   与摘要，应用压入一次 undo 快照。AI 不直接落盘。
6. **输出可见、历史持久、切页不中断**：一次运行产出完整 `Project` 快照；
   “应用并查看”跳转剪辑页并播放；成功运行写入本机 `AgentRunHistoryStore`
   （最多 20 条完整工程快照），支持重新应用与删除；运行 Task 归
   `TimelineDemoModel` 持有，切页不取消，只有停止/新运行/取消才结束。
7. **字幕不再复述提示词**：`ThemeCaptionPlanner` 提示词把用户主题视为主题而非
   文案，拒绝提示词回显/标题回显/“以X为主题”模板并重试一次；画面信息来自
   镜头描述/转写/场景标签。未命中素材信息时只记为非致命警告。
   `SubtitleStyle` 提供字体、字号、颜色、描边、底条、位置；默认在下方安全区
   （`positionY` 0.34–0.37），电影风为米白细描边无底条，不再默认居中白字黑条。
8. **平台门槛提升到 macOS 26 / Swift tools 6.2**（AppUI、AutoEdit、
   MediaTools 与 Xcode 工程），因为 Swarm 使用 macOS 26 SDK 能力。
9. **删除旧 AppUI 侧边 `AssistantPanel`**：剪辑页不再挂旧模板生成面板，
   只保留检查器。

## 后果

- 正面：一条对话即可完成排序、裁切、调速、调色、LUT、字幕与样式等多步编辑；
  提示不足时代理可以提问；失败后可在同一会话里继续修；工具失败以结构化结果
  回到模型而不是直接打断整次生成。
- 成本与风险：vendored Swarm 需要随上游升级时重放补丁；没有公开 HITL API
  意味着审批/提问完全依赖我们的执行器正确挂起和恢复（取消时必须恢复
  continuation，否则卡片会卡住或泄漏）；本仓库环境没有真实 DeepSeek key，
  真实联网行为无法由自动化测试证明，只能靠 `URLProtocol` 桩与 scripted seam
  覆盖循环与 UI 状态机。
- 工具面仍有已知缺口（见 `SubtitleStyle` 工作项报告）：`insert_text_clip`
  带样式但没有位置参数；`set_clip_text` 是整体替换，省略样式字段会回退默认值。
  需要另开 schema 变更（ADR + 人类批准）补齐；当前由系统提示词指导模型在
  需要时同时调用 `set_clip_transform` 或重新发送完整样式字段。
- 旧 UI 的模板/主题成片入口被移除；`TemplatePlanner`、`ThemeReelComposer`、
  `ThemeFallbackPlanner`、`ThemeReelLook` 等库代码仍在，CLI 与测试继续可用。

## 备选方案

- 只修旧模式的报错：能缓解症状，但四条路径的重复校验和“只会套字幕”的
  能力上限仍在，被否决。
- 采用 swift-harness：端侧 FoundationModels 与 cloud-first/DeepSeek-only
  铁律冲突，被否决。
- 采用 adventurers-harness 作为依赖：生态/接口不匹配，只采纳其 gate 思路。
- 自己再写一套内循环：已有一版且维护成本高；Swarm 提供成熟循环，自己保留
  工具与门禁，边界更清晰。
