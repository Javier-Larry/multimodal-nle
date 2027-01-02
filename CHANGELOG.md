# Changelog

Notable changes are documented here. This is a preview; the version is
`0.1.0-preview.0` and the interface may change.

## Unreleased

### Added — 多机位、素材整理与自包含工程包 (2027-01-02)

- 多机位：`get_multicam` 查看当前序列的多机位组与激活机位，`manage_multicam` 可从多个角度素材创建独立机位轨道（或把不同视频轨上的等长片段链接成组）并切换/解除，`change_cam` 一次切换整组可见机位；复用 `linkGroupID` 与轨道 `isHidden`，不改变 L1 数据模型，切换走版本、undo 与自动保存。
- 素材整理：`search_media` 用本机语义素材库按自然语言找镜头并返回当前序列引用位置；`organize_media` 仅允许在工程目录内重命名、移动或删除未被引用的素材文件，同步更新素材 URL 并保存工程，拒绝路径穿越与覆盖已有文件。
- 自包含工程包：`export_project_package` 将工程与可访问素材复制为 `.mnlepackage/Project.mnle + Media/`，`import_project_package` 打开工程包并优先从包内素材补链。
- Harness 工具总数增至 85；AppUI 新增多机位生命周期、媒体整理安全边界和工程包往返测试。验证：SwiftLint strict 0 violations，AppUI 144 tests / 34 suites 通过。

### Added — 代理编辑工具箱、技能库与逐词字幕 (2027-01-02)

- **代理能自己完成整段剪辑**：新增 21 个 App 侧编辑工具，总数 78 个——时间线/素材/调色检查与成片抽帧、项目与序列管理、导入与批量增删移片段、交换素材、复制片段设置、undo/redo、分屏/PiP/网格布局、片段同步与链接组、Lottie 渲染并插入时间线、逐词字幕、效果预设和剪辑技能库。所有写操作沿用同一个版本校验、一次 undo 快照与立即持久化路径。
- **剪辑技能库**：内置分级调色、字幕样式、口播粗剪、多机位、按时间线反推技能、音效节奏 6 个 `SKILL.md`；写入 `DSH_HOME/skills`，Harness 可原生发现，`read_skill`/`manage_skills` 可读、可增删改自定义技能，内置技能只读。
- **文字与字幕**：`ClipText` 持久化 `maxWidthFraction`/`maxHeightFraction`，旧工程兼容；新增 5 种逐词字幕动画（pop/typewriter/karaoke/bounce/fade），支持单行/多行与安全区位置。
- **效果预设与 Lottie 叠加**：8 个内置效果预设可应用或追加到片段；Lottie JSON 可渲染为透明 ProRes 4444 并作为新片段插入顶部视频轨。
- **工具断言更新**：schema v8，AgentToolBridge 列表断言改为 78 个名称唯一工具。
- **验证**：SwiftLint strict 0；TimelineCore 299、EditTools 75、RenderPipeline 206、Interchange 16、MediaTools 16、AutoEdit 224、AppUI 144；semantic 55、agent 47。未打包 App，未做真实联网 smoke。

[![](https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white)](https://github.com/deepseek-ai/deepseek-harness)

### Added — 底层能力、能力中心与本机语义工具 (2027-01-02)

- **渲染与动效底层**：新增 9 个 Metal 效果内核（库层）、`RichTextRenderer` 富文本渲染（渐变/描边/阴影/对齐/竖排/CJK+emoji fallback）、Lottie 子集解析与透明 ProRes 4444 导出、`AudioSync` 音频对齐、`AudioDenoiser` 谱减降噪与实测报告。
- **交付与交换**：`HDRSequenceExporter` 导出 HEVC Main10 + BT.2020（HLG/PQ）HDR `.mov`；新增 `FCPXMLExporter`/`XMEMLExporter`，`nle-interchange` CLI 同步支持。
- **本机语义素材库**：新增 `MediaLibraryService`、时间线感知转写/去词/字幕生成与 Python sidecar 说话人分离；`EmbeddingIndex` 持久化到缓存目录，sidecar 重启后仍可搜索。
- **能力中心**：AI 页头新增「能力中心」sheet，可本机索引全部素材、语义搜索、生成时间线转写文字、导出 HDR/FCPXML/XMEML、降噪音频、渲染 Lottie JSON。索引/搜索/转写在后台线程执行，不阻塞 UI；`MediaLibraryError` 显示中文真实错误，无音轨素材不再打断时间线转写。
- **9 个效果内核接入时间线**：`Clip.effects` 线性效果链、渲染管线/嵌套/转场/导出、检查器「特效」页与 `set_clip_effects`（替换/追加/清空，最多 16 个，旧工程默认无效果）。
- **富文本进入时间线**：`ClipText` 增加渐变、垂直对齐、圆角背景、阴影、行距、字距，检查器文字页、`RichTextRenderer` 与 `insert_text_clip`/`set_clip_text` 全部接通；旧 JSON 用默认值解码。
- **工具 schema 升到 v8、扩到 57 个**：30 纯时间线 + 13 媒体 + 2 host + 12 App 侧本机底层工具（新增 `add_transcript_captions`、`remove_transcript_words`、`denoise_and_apply_clip`、`analyze_audio_sync`、`diarize_timeline`，其中前三个为可写工具，走同一版本/undo/持久化路径；其余 7 个为只读/导出），路径限工程目录，不调用云端模型。
- **能力中心扩展**：生成字幕到时间线、精确删除转写文字、降噪并插入新音轨、参考/目标音频同步分析、说话人分析。
- **ADR 0028** 记录 `Clip.effects` 与 `ClipText` 的 additive 模型/工具变更。
- **验证**：SwiftLint strict 0 / 532 files；AppUI 136、AutoEdit 202、RenderPipeline 205、Interchange 16、TimelineCore 287、EditTools 71、MediaTools 16；semantic 55（ruff/mypy strict）、agent 47（ruff/mypy strict + pytest）。剩余缺口见 `docs/capability-gap.md`。

### Changed — embedded DeepSeek Harness (2027-01-02)

- **AI 页改用内嵌 DeepSeek Harness Web 工作区**（ADR 0027）：`DSHWebController`
  在首次进入 AI 页时启动本地 `@deepseek-ai/dsh@0.4.0-rc.2 web`，在 `WKWebView`
  中加载带一次性 token 的 loopback 页面；控制器由 `TimelineDemoView` 持有，切页
  只隐藏不中断。Keychain 中的 DeepSeek key 仅通过子进程环境变量传入。
- **57 个剪辑工具经私有 MCP 桥接**：`AgentToolBridgeServer` + 单文件 stdio helper
  `nle-mcp` + `NLEToolBridge`/`AppAgentToolBridge` 把 30 个纯时间线工具、13 个
  `MediaTools` 工具、2 个 host 工具（`terminal`/`web_search`）与 12 个 App 侧本机底层工具全部暴露给 Harness；
  纯工具走 `ToolEngine` 原子事务与 `expected_timeline_version`，媒体工具由
  `MediaToolEngine` 执行，host 工具默认关闭、需在 AI 页头部打开「允许联网工具」，
  `terminal` 仍受工程目录沙箱限制。成功变更立即写入实时 project、压入一次 undo
  快照并激活当前序列，同时立即写回已另存的 `.mnle` 或写入自动保存副本。
- **AI 页裁剪为剪辑工作区**：DSH patch 禁用插件管理、文件/终端/浏览器/文档侧栏、
  代码查看、任务/日程/目标等非剪辑插件；不能禁用的 `ui-workspace` 只隐藏其可见
  工作区标题与行、保留会话列表，并自动跳过预览版引导。
- **本地打包**：`tools/package-app.sh` 内嵌兼容 Node（`^24.22.3` 或 `>=26.13.1`）、
  DSH `node_modules` 与 `nle-mcp`；重签 Node 以允许原生 `.node` 插件加载，App 只做
  ad-hoc 签名。`DSHWebControllerSmokeTests`（`NLE_TEST_DSH=1`）验证真实本地 DSH
  子进程与 MCP helper 启动。
- **全新安装首次打开 AI 页**：自动为空的 Harness 数据目录写入一个默认工作区
  与会话，输入框可直接编辑。`--nle-dsh-home <path>`（及 `NLE_DSH_HOME`）可把
  Harness 会话数据指向隔离目录，用于截图与冒烟测试。
- 原 ADR 0026 的 Swarm 代理代码、候选/审批卡片与历史保留编译，但不再由 AI 页启用；
  `docs/adr/0026` 状态改为被 ADR 0027 部分取代。测试：AppUI 129、AutoEdit 161；
  SwiftLint strict 0；真实 DeepSeek 联网未在本环境验证。

### Changed — unified Swarm agent (2026-12-28)

- **AI 剪辑重做为单代理单会话**：模板 / 自由主题 / 剪辑指令 / 主题成片 / Only Cut
  等模式从 App 中移除，AI 页只有一个输入框和一次对话。DeepSeek 代理自行决定
  回答、提问（`ask_user`）或调用 44 个 typed tools；支持在同一会话里继续修、
  联网工具 `terminal`/`web_search` 每次执行前单独批准、拒绝时返回结构化
  错误；结果先作为候选展示（确定性结构检查、摘要、轮次/工具计数），
  **应用并查看** 才写入时间线并跳转剪辑页播放，一次撤销可恢复；已应用的
  运行写入本机历史（最多 20 条完整工程快照），可重新应用或删除；运行 Task 归模型
  持有，切页不取消，支持停止并清理。
- **运行时改为 vendored Swarm 0.6.6 lean 核心**（`vendor/Swarm` +
  `vendor/swift-log` 1.18.0；ADR 0026）：AutoEdit 通过本地路径依赖 Swarm，
  请求/流式/工具执行/重试/上下文/会话由其负责；工具执行仍由本仓库
  `ToolEngine` 与结构化错误权威驱动，审批与提问由 AppUI continuation 阻断。
  最低系统门槛升至 macOS 26，Swift tools 6.2（AppUI / AutoEdit / MediaTools
  与 Xcode 工程）。
- **字幕样式与真实性**：新增 `SubtitleStyle`（字体/字号/颜色/对齐/描边/
  底条/位置与主题预设），字幕默认位于下方安全区，不再一律居中白字黑条；
  `ThemeCaptionPlanner` 不再把提示词原样当字幕，拒绝提示词/标题回显和
  “以X为主题”模板并触发一次修复，结合镜头描述/转写/场景标签生成字幕，
  无素材依据时只提示非致命警告。`TemplateCompiler` 在无样式时保持旧默认值，
  有样式时完整应用；`insert_text_clip`/`set_clip_text` 已支持这些样式字段
  （位置与部分更新仍为已记录的工具 schema 缺口）。
- **Nucleus 棱体**：改为镂空线框二十面体（只描边、顶点光点、柔和辉光，面内
  透明）；空闲缓慢呼吸，AI 输出时快速旋转，等待回答/审批时变为青蓝色，
  其余状态保持纯灰阶。

### Added

- `AutoCutOutcome.stopReason` explains why the bounded refinement search
  stopped (`gatesSatisfied`, `noImprovement`, or `refinementLimit`), and
  `AutoCutReport` records it as `stop_reason`.
- `AutoCutConfiguration.stopWhenGatesPass` (default `false`) lets callers stop
  at the first structurally passing candidate. The default keeps the existing
  quality search because the minimum pacing gate is lower than the observed
  slow-burn target.
- AI 剪辑指令 now has **先计划 / 开剪 / 只剪这一段** modes. Plan mode is
  read-only, exposes only `get_timeline` plus optional `web_search`, rejects
  mutating calls, and shows a plan card with **按计划开剪**; cut mode is the
  existing tool loop and candidate flow. **只剪这一段 (Only Cut)** opens a clip
  picker and enforces the selected target at the tool layer: only clip-scoped
  tools are exposed, every call must address the target clip id, and split,
  insert, overwrite, delete, track and marker tools are rejected before the
  engine runs. A missing or stale target is refused before the model is called.
- Template mode no longer imposes a fixed duration. `TemplatePlanner` derives
  the cut from the imported material (intro + outro + usable visual durations;
  photos keep their 3s import duration) when no target is supplied, and the app
  no longer passes a target. Free-theme mode keeps its explicit duration slider.
- The AI page adds **主题成片 (theme reel)**. It uses only the visuals and
  music already in the project: DeepSeek plans shots from the local media
  catalogue and writes captions, while `ThemeReelComposer` builds a normal
  editable `TemplatePlan`/`Sequence`. Captions can be auto / on / off (a pure
  scenery prompt may omit them). Local music is optional: with no track the cut
  has no audio track; a selected track must cover the cut. `ThemeReelLook`
  applies an editable look and short music
  fades. The candidate can be previewed, applied as a new sequence, appended,
  or discarded; undo/save/export use the existing paths. **No material is
  searched for or downloaded by this mode.** The automatic target follows the
  imported visual duration (capped at 120 seconds), and the dock exposes
  explicit 15–90 second targets.
- The AI page is now a harness-style single column: the conversation is
  full-width, the composer sits at the bottom, and the mode bar plus a
  collapsible parameter tray live directly under the composer instead of in a
  right sidebar.
- The edit-agent transcript now compacts old tool results and assistant prose
  locally when `contextCharacterBudget` is exceeded. The outcome, candidate
  cards, and plan cards report compaction count and characters saved.
- The app now has the **Nucleus** visual system: cold, near-black graphite
  surfaces, steel/chrome hardware, ice-white accents, shared design tokens, and
  a real 3D-projected glowing icosahedron agent that is strictly black and white
  in every state. The AI welcome state keeps its mode-aware starter prompts,
  which only prefill the composer and expand the parameter tray. The orb rotates
  and breathes with real idle/working/streaming/attention states (speed and glow
  only, never hue) and pauses off-screen or inactive.
- Project browser, all five workspaces, the AI side panel, settings, onboarding,
  help, text/sticker sheets and the custom AppKit timeline now share the same
  cold material and typography language. Real app captures live under
  `docs/assets/nucleus-*.webp`, including the Only Cut picker and armed state.

### Changed

- The timeline keeps its geometry and hit regions, but adopts the cold graphite
  palette, outlined track badges, cold focus selection and ice-white playhead.
- The project browser footer now describes the cloud-first product accurately
  (DeepSeek intent generation, deterministic local timeline execution). The
  preview hero calls out the Nucleus agent instead of showing a blank chat.
- Audio fader gain is displayed as 0–100% while still committing the same
  clamped linear value to the timeline.

### Fixed

- The colour page effect chain no longer lights the grade stage when no clip is
  selected.
- **主题成片** now owns its generation task on `TimelineDemoModel`, so switching
  pages does not cancel a running cut. Successful candidates are saved to a
  local history (last 12) with **查看 / 应用并查看 / 清空** actions; **应用并查看**
  applies the generated sequence, switches to the edit page and starts playback.
- **主题成片** text animation for very short subtitle pieces is clamped to the
  clip duration, with exact zero/duration endpoints for the first and last
  keyframes so a Double round-trip cannot exceed the clip; the look/music-fade
  polish is best-effort, so one invalid animation or audio parameter no longer
  fails the whole compile.
- **主题成片** no longer rejects a caption because its text is too long for
  the shot. Long lines are split into sequential subtitle clips inside the
  shot, so one verbose line cannot fail the whole generation.
- **主题成片** no longer fails with a generic `AgentClientError error 2` when
  the cloud shot planner cannot hit an exact duration sum. Automatic duration
  is rounded to whole seconds, and an invalid cloud visual plan now falls back
  to a deterministic local shot plan before captioning, look, compile and
  undo. Client/server errors now surface the real DeepSeek or sidecar message
  instead of Swift's generic enum description.

## [0.1.0-preview.0] - 2026-12-26

First public source preview.

### Highlights

- A DeepSeek-native AI surface: one verified DeepSeek connection drives theme
  planning, the instruction tool loop, streaming candidates, self-review, vision
  review and DeepSeek web search.
- A typed, versioned timeline: atomic plans, rollback, one-step undo and up to
  three scored candidates — the model never edits pixels directly.
- Native macOS editor: four work pages, layered Metal compositor, keyframes,
  colour / LUT / chroma key / masks, nested sequences, templates, subtitles,
  interchange and delivery checks.

### Changed

- The app now exposes DeepSeek only; legacy local, Ollama and third-party
  provider selections are migrated away and the provider pickers are removed.
- "Verify and connect" combines key verification and network consent. A failed
  verification keeps the previously working key.
- Image-bearing requests use DeepSeek's vision model (`deepseek-flash`) while
  text and tool-call turns use `deepseek-chat` (per DeepSeek's API docs at the
  time of the preview).
- README, privacy notes and support scope are rewritten for the online,
  DeepSeek-first preview.

### Added

- `check` method on the agent sidecar and `AgentClient.check` for a real
  one-request key verification; clearer 401 / 402 / 429 / 5xx / network errors.
- Shared AI settings between the AI page and the side panel.
- MIT license, changelog, privacy, contributing and security documents, and a
  tag-driven GitHub Release workflow.
- GitHub CI now covers all seven Swift packages, including `Interchange` and
  `MediaTools`.

### Fixed

- Fresh-clone tooling: wrappers fall back to normal system tools when the
  repo-local toolchain is absent, and the machine-specific Python symlink is no
  longer tracked.
- Missing agent/semantic sidecar and package-specific paths in CI.
- Export queue, autosave, missing-media relinking and project browsing in the
  app (from the existing working tree).

### Known limitations

See the README for the full list: source preview only (no signed app), DeepSeek
only, sidecars not bundled, no MCP transport, and no multi-template
composition yet.
