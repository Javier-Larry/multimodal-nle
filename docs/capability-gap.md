# 能力对照：Nucleus Cut vs Palmier Pro 公开 GPL 快照

> 核对日期：2027-01-02。  
> 对方基线：`palmier-io/palmier-pro` 的 `last-gpl-source` 快照（对应 v0.7.6 一代；之后闭源的 v1.x 能力只会更多）。  
> 我方基线：提交 `47652b2`（44 个 MCP 工具 = 29 时间线 + 13 媒体 + 2 host + 内嵌 DeepSeek Harness 工作区）。  
> 本文是能力盘点与补齐顺序依据，不代表产品方向要照抄 Palmier（它是 GPL，且带账号、积分、生成模型基础设施）。

> **进展更新（2027-01-02，提交前工作树）**：下文表格是补齐前基线，保留作对照；本轮已落地并验证：
> - 渲染底层：9 个 Metal 效果内核已通过 `Clip.effects` 进入时间线/渲染链/检查器「特效」页与 `set_clip_effects` 工具；`RichTextRenderer` 富文本样式（渐变/垂直对齐/圆角底/阴影/行距/字距）已进入 `ClipText`、检查器文字页与 `insert_text_clip`/`set_clip_text`；Lottie 子集解析/渲染/透明 ProRes 导出、`AudioSync`、`AudioDenoiser`、HDR HEVC Main10（HLG/PQ）、FCPXML/XMEML 导出。
> - 语义/转写：`MediaLibraryService` 索引/语义搜索（`EmbeddingIndex` 持久化，sidecar/App 重启后仍可搜）、时间线感知转写/去词/字幕生成、sidecar 说话人分离。
> - App/代理接入：AI 页「能力中心」sheet（索引/搜索/转写/HDR/XML/Lottie/降噪/生成字幕/精确去词/降噪并插入/音频同步/说话人分析）；`AgentToolBridge` 暴露 12 个本机底层工具（其中 3 个可写，走同一版本/undo/持久化路径），Harness 工具总数 44→57，工具 schema 升到 v8。索引等同步工作已移到后台线程；无音轨素材不再让时间线转写报错。
> - 仍未做：生成式模型、账号/计费、自动音频轨/节拍生成、自包含工程包压缩分发等见下表 P2；素材整理、项目/时间线管理、多机位、布局/片段同步/链接、技能库已补齐。
>
> **进展更新（2027-01-02，第二轮）**：代理编辑工具箱已落地：项目/序列管理、导入素材、批量 move/remove/add、swap_clip_media、copy_clip_settings、undo/redo、布局/PiP/网格、片段同步与链接、Lottie 叠加、逐词字幕 5 种动画、8 个效果预设、6 个内置剪辑技能与技能库工具；工具总数 78，详见 AGENTS §0 与 CHANGELOG。

## 一句话结论

不是差几个工具名，差的是四条底层能力线：

1. **素材可感知**：代理看不到画面、没有镜头级渲染帧、没有口播文本、没有语义检索/素材整理。
2. **渲染与文字表现力**：本轮已补齐 9 个 Metal 效果内核并接入时间线、富文本样式、HDR 导出、Lottie 子集与逐词字幕基础能力；仍缺效果预设、逐词动画模板等。
3. **音频/语义侧车**：本轮已把索引/语义搜索/时间线转写/去词/字幕/说话人/降噪/音频同步接入能力中心与 12 个本机工具；仍未做自动剪辑音频轨道与节拍生成。
4. **工作流与生态**：本轮后我有 57 个工具（30 纯时间线 + 13 媒体 + 2 host + 12 本机底层），仍缺 Skills 机制/社区技能库、项目/时间线管理工具、生成模型与账号/积分/更新通道。

## 工具层对照（52 vs 44）

| 能力 | Palmier 公开快照 | 我方现状 | 缺口/备注 |
|---|---|---|---|
| 代理看时间线 | `inspect_timeline` 渲染成片帧并带网格坐标 | 只有 `get_timeline` JSON | 代理对画面结果是盲的，改完只能靠用户看 |
| 看素材 | `inspect_media`（图片/视频抽帧+转写+音频转写+EXIF+尺寸）、`capture_frame` | 无 | 没有素材级视觉/元数据入口 |
| 搜素材 | `search_media` 语义视觉+口播检索、`organize_media` 文件夹/移动/重命名/删除 | 无 Agent 工具 | `services/semantic` 已有本地 embedding 检索雏形，未接 DSH |
| 导入/项目管理 | `manage_project`、`import_media`、多时间线创建/切换/复制、`set_project_settings` | App UI 有工程浏览器/多序列；工具无 | 代理不能开/建/切工程，也不能改 fps/分辨率 |
| 片段编辑 | `add_clips`/`insert_clips`/`move_clips`/`remove_clips`/`split_clips`/`ripple_delete_ranges`、音频自动链接 | insert/overwrite/ripple/trim/split/slide/slip 等细粒度工具 | 没有显式 move/remove/批量 add/片段链接 |
| 片段属性 | `set_clip_properties` 组合式（时长/变速/音量/透明度/淡入淡出/裁切/边缘）、`set_keyframes` 多属性、`swap_clip_media`、`copy_clip_settings` | 变换/混合/转场/变速/动画/音频/调色/LUT/色键/遮罩/文字/曲线/二级限定器分开设 | 缺 swap media、复制片段设置、音频/透明度以外的关键帧（依赖 transform/音量关键帧）；这是两边模型不同，不全是缺陷 |
| 轨道/布局/同步 | `manage_tracks`（重排等）、`apply_layout`（分屏/PiP/网格）、`sync_clips`（时间码/音频相关）、`manage_clip_links` | add/remove/update_track | 无布局模板、无片段同步、无链接组 |
| 多机位 | `manage_multicam`/`change_cam`/`get_multicam` | 无 | 无多机位工作流 |
| 字幕/文本 | `add_texts`、`update_text`、`add_captions`（自动转写字幕、模板、逐词动画、描边阴影背景等） | `insert_text_clip`/`set_clip_text`；基础样式（字体/字号/颜色/描边/底条/对齐） | 无自动加字幕工具；富文本/阴影/逐词动画/字幕预设缺（本轮开始补渲染层） |
| 转写与文字剪辑 | `get_transcript`（时间线删除后仍正确）、`remove_words`、`remove_silence` | 只有 `remove_silence`（静音检测） | 无时间线感知转写、无按词删除；语义侧车有 whisper 但未接 |
| 音频增强/节拍 | `denoise_audio`（DeepFilterNet3 降噪）、`detect_beats`、说话人/VAD/speech mask | `measure_loudness`、`measure_audio_levels`、`normalize_clip_loudness`、`analyze_music_structure`、`remove_silence` | 无降噪、无说话人分离、无节拍工具（库层有 BeatAnalyzer）；音频同步/降噪本轮在补 |
| 颜色/效果 | `apply_color`、`inspect_color`（渲染帧+示波器+色相直方图）、`apply_effect`（多种 look/FX） | set_clip_color/lut/curves/secondary_grade；UI 有示波器 | 无 inspect_color、无通用效果链/预设；底层特效内核本轮开始补 |
| 位置/关键帧/动效 | `setKeyframes` 多属性、文字逐词动画、Lottie 导入 | transform/audio 关键帧、文字淡入/滑入/打字机；无 Lottie | Lottie 本轮开始补 |
| 生成式 | `list_models`、`generate_video`/`generate_image`/`generate_audio`（TTS/配音/音乐/音效）、`upscale_media` | 只有程序化 `generate_supplemental_clip`、`generate_3d_text` | 整条生成模型/账号/计费链路缺失；本轮不做 |
| 导出/交换 | `export_project`/`manage_exports`：H.264/H.265/ProRes + FCPXML + XMEML + 自包含 `.palmier` 包；HDR 导出 | 导出队列/历史、H.264/HEVC/ProRes、OTIO、SRT/VTT、`.mnle`（引用素材+书签，不内嵌） | 无 FCPXML/XMEML/HDR/自包含包；本轮开始补 FCPXML/XMEML/HDR |
| 撤销/版本 | `undo` 工具；产物版本 | 每次工具调用自动压 undo 快照，UI 可撤销；无 `undo` 工具 | 代理不能自己撤销一步 |
| 技能 | `read_skill`/`manage_skills` + SKILL.md store + 社区目录 + 系统提示注入 | 44 工具里无；App 无剪辑技能库 | DSH 平台本身有 skill 机制，但我们没做任何剪辑 skill/技能管理 |

### 我方在公开快照里有的独有能力（不是全面落后）

- 细粒度剪辑：slide / slip、独立转场/混合模式工具、遮罩与蒙版路径关键帧跟踪、LUT/二级限定器/曲线字段级操作。
- 分析与跟踪：`track_text`/`track_mask`/`track_targets`、`analyze_music_structure`、响度测量/归一化、音频电平。
- 3D 文字（SceneKit 渲染透明 ProRes 4444）、程序化补充片段、创意导演/蓝图工具。
- 离线安全沙箱的 host `terminal`（仅 curl/wget）与 `web_search`（显式联网开关）。
- 本地可运行的 CLI/包分层与较严的测试约束（L1 不依赖 UI、工具 schema 有 YAML 漂移测试）。

## Skills 对照

Palmier：

- 技能是 `~/.palmier/skills/<id>/SKILL.md`，YAML frontmatter + 指令正文；工具 `read_skill`（加载全文）、`manage_skills`（增删改查）。
- 系统提示列出已安装技能的 name/description；模型需要时再读全文，属于过程性记忆。
- 社区目录 `palmier-io/palmier-skills` 当前 13 个：caption-templates、character-pipeline、cinematic-motion、color-grading、create-skill-from-timeline、motion-graphics、multi-cam-editing、podcast-ad、timeless-love-story、ugc-editing、ugc-photo-prompts、ugc-video-prompts、video-prompting。
- 设置页有技能管理/详情/删除确认，社区技能自动安装。

我们：仓库内没有任何 skill 存储、目录、工具或内置技能。内嵌 DSH 本身有 skill 能力，但没有把剪辑技能库接出来。  
建议后续：`SKILL.md` 存储 + 内置剪辑技能（分级、字幕样式、多机位、口播粗剪、按时间线反推技能）+ `read_skill`/`manage_skills` 工具（需先走 schema 审批）。

## 底层对照

| 层 | Palmier 公开快照 | 我方现状 | 本轮动作 |
|---|---|---|---|
| 合成/效果 | 13 个 CIKernel（ChromaKey、Clarity、EdgeRounding、Glow、GradeCurves、Grain、HighlightsShadows、HueCurves、LUTTetra、Levels、Vignette、Wheels 等），EffectRegistry 20+ 预设 | AVFoundation + 自写 Metal 合成：变换/透明度/混合/转场/调色/LUT/色键/遮罩/二级限定器/曲线 | 新增独立 `MetalEffectRenderer` 内核：blur/sharpen/glow/vignette/grain/pixelate/halftone/edgeDetect/chromaticAberration（库层，尚未入时间线 schema/工具） |
| 文字 | Rich text、阴影/描边/背景/渐变/逐词动画/倾斜/逐字字幕 | `TextRasterizer`（CoreText 基础） | `RichTextRenderer`：对齐/竖排锚点/渐变/描边/阴影/圆角底/字距行距/换行/CJK+emoji fallback；`TextRasterizer` 委托它 |
| 动效 | Lottie 导入/渲染 | 无 | 子任务补 Lottie 子集渲染 |
| 转写/语义 | on-device 转写、说话人、VAD/speech mask、DeepFilterNet3 降噪、AudioSyncCorrelator、视觉搜索索引 | `services/semantic`：faster-whisper small、Chinese-CLIP ViT-B/16、PyAV 场景检测、向量检索；AutoEdit `SemanticClient` 可调用；未接 DSH 工具 | 子任务补：媒体库语义检索/转写编辑/字幕生成/说话人/音频同步/降噪库层，并接 sidecar 协议 |
| 导出 | H.264/H.265/ProRes + FCPXML + XMEML + `.palmier` 包 + HDR | H.264/HEVC/ProRes、OTIO、SRT/VTT、`.mnle` | 子任务补 FCPXML、XMEML、HDR、Lottie |
| 生成 | 模型目录、成本预估、任务提交、占位素材、云端生成/放大 | 无 | 不在本轮；需要产品与计费决策 |
| 账号/云/运维 | Clerk/Convex 账号与积分、后端存储、Sentry/PostHog、Sparkle 更新 | BYOK DeepSeek Keychain；无账号/云/遥测/自动更新 | 不做（本地优先、零账号） |
| Agent 架构 | 自研多厂商 Agent + 外部 MCP HTTP；52 工具；版本化变更 | 内嵌 DSH Web 工作区 + Unix socket/stdio MCP helper；44 工具；App 侧 schema/autosave/undo | 保持 DSH 路线；补素材感知与技能，而非重写 Agent |

## 建议补齐顺序（先底层）

1. **P0 本轮**：可复用渲染与交换底层（特效内核、富文本、Lottie、HDR、FCPXML/XMEML）；素材语义库（转写、去词、字幕、检索、说话人、同步、降噪）；全部以纯库/CLI 先落测试，不先改 44 工具 schema。
2. **P0 下一轮**：把上述能力接到 App/DSH：先做只读/分析类工具（inspect timeline 渲染帧、search_media、get_transcript、inspect_color），再做编辑类工具（remove_words、add_captions、denoise_audio、apply_effect、sync_clips）；每加一个工具走 YAML spec + 实现 + 单测 + prompt 更新 + 人类批准。
3. **P1**：技能库（SKILL.md + 内置剪辑技能 + 管理 UI）；多机位/布局/片段同步/片段链接；项目管理工具；undo 工具。
4. **P2**：生成式模型（TTS/图像/视频/放大）、账号与计费、自包含工程包；这些需要单独商业与技术决策，不照搬 GPL 代码。
