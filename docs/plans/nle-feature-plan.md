# NLE 功能差距计划

对照用户给出的完整 NLE 功能清单，逐项盘点现状、评估难度、给出实现方式。
仓库现状以 AGENTS.md §0 为准：L1 时间基元 + 模型 v2（多轨、轨道标志、内嵌原声、渲染字段）、
四种编辑（insert/overwrite/ripple/trim）、剃刀/滑动/滑移、序列标记、undo/redo、L2 分层
Metal 合成、播放预览、视频导入、H.264/HEVC/ProRes 导出、平台预设、`.mnle` 工程保存/打开、
变换/透明度/混合模式/转场、关键帧/缓动、常速变速、音频增益/淡化/音量关键帧已完成；
调色/蒙版、L3/L4、UI/agent 接线未实现。
代理（Proxy）功能已由人类决定取消，不再排期。

## 难度标尺

| 级别 | 含义 | 大致工作量 |
|---|---|---|
| ★ | 纯 UI 或纯组合，不动模型 | 数天 |
| ★★ | 有逻辑，但落在单层内，无破坏性变更 | 1 周内 |
| ★★★ | 跨层协作或需要新子系统（Compositor、sidecar） | 1–3 周 |
| ★★★★ | 涉及 L1 破坏性模型变更（ADR + 迁移）或新渲染架构 | 2–4 周 |
| ★★★★★ | 研究性质/依赖重模型/时间模型根本性扩展 | 1–2 月+ |

所有 ★★★★ 以上（动 L1 模型、序列化、tool schema）按宪法走：更新 spec → 迁移脚本 → ADR → 人类批准。
所有 ★★★ 以上先写不变量测试（红）再实现（绿）。

---

## 一、基础剪辑与时间线

| # | 功能 | 现状 | 难度 |
|---|---|---|---|
| 1.1 | 多轨道时间线 | ✅ 多视频/音频轨、顶层优先、增删与静音/隐藏/锁定 | — |
| 1.2 | 轨道高度可调 | ✅ 可拖动行底边（44–140pt） | — |
| 1.3 | 剃刀工具（切割） | ✅ L1 split + 画布剃刀模式 | — |
| 1.4 | 波纹编辑（删除吸附填补） | ✅ ripple 已实现 | — |
| 1.5 | 滑动 Slide（换位置不变时长/内容） | ✅ L1 slide + Option+拖动 | — |
| 1.6 | 滑移 Slip（换内容不变位置/时长） | ✅ L1 slip + Option+Shift+拖动 | — |
| 1.7 | 三点/四点编辑 | 部分（底层操作已有，无源监视器） | ★★ |
| 1.8 | 素材标记与标签分类 | 部分（序列时间点标记已做；素材库/标签未做） | ★★ |
| 1.9 | 嵌套（序列打包为片段） | ✅ L1 引用 + L2 递归展开 + 进入/退出编辑 | — |
| 1.10 | 代理（Proxy）生成 | ⛔ 已取消（人类决定） | — |

### 1.1 多轨道时间线 ✅
- **已实现**：L1 `Sequence.tracks` 为显示顺序，视频前者压后者，音频全部混音；轨道名称与
  静音/隐藏/锁定标志；增删轨道（视频插顶部、音频追加、非空轨道拒绝删除）；锁定轨道拒绝
  一切片段编辑。JSON 升到 v2，v1 自动迁移（ADR 0007）。
- **L2**：`CompositionPlan.make(sequence:)` 把可见视频轨按顶层优先压平成单轨（保留空隙），
  每条未静音音频轨单独成 composition track 由 AVFoundation 混音。
- **待办**：真正的 alpha 混合、轨道重排 UI、per-track blend mode 留给 M3 Compositor。

### 1.2 轨道高度可调 ★
- **实现**：纯 UI。`TimelineCanvasView` 轨道头加拖拽手柄，高度存 `TimelineDemoModel` 的
  UI 偏好（不进 L1 工程 JSON）。剪辑点命中测试按当前高度计算。

### 1.3 剃刀工具 ★★
- **实现**：L1 已有标准切开语义（左半保留原 ID、右半新 UUID），补一个公开
  `Project.splitClip(at:in:track:)` API + 单测，然后暴露 UI（R 键切换剃刀，画布点击即切）
  和 agent tool `split_clip`。撤销走现有 snapshot 栈。

### 1.5 滑动 Slide ★★
- **实现**：新 L1 操作 `Project.slidingClip(_:to:)`——片段整体沿时间轴平移 dest range，
  source range 不动。不变量：目标位置不得与相邻片段重叠（撞上即拒绝或推挤，v0 选择拒绝，
  返回 `invariant_violation`）。UI：Option+拖动片段主体。

### 1.6 滑移 Slip ★★
- **实现**：新 L1 操作 `Project.slippingClip(_:sourceStart:)`——dest range 不动，source
  窗口平移。不变量：新 source range 仍完全落在素材时长内（需要素材时长表，AppUI 已有
  `assetDurations`；L1 层校验靠调用方传入 asset duration，L1 保持零 IO）。
- UI：Option+拖动片段内容区（显示双画面是后置美化）。

### 1.7 三点/四点编辑 ★★
- **实现**：纯 UI/状态机，L1 的 insert/overwrite/trim 已够用。补：IN/OUT 点状态
  （sequence in/out、source in/out）、"执行三/四点"按钮映射到现有操作。缺点的组合直接返回
  结构化错误提示，不静默猜测。

### 1.8 标记与标签 ★★
- **实现**：L1 加 `Marker`（时间点/区间、颜色、备注）挂在 Sequence 和 Clip 上；JSON schema
  加可选字段（向后兼容，不破坏 v1 读取）。标签体系先做颜色 + 文本，不做素材库（素材库
  属于 Asset Registry，另行立项）。UI：标尺上画彩点，M 键打标。

### 1.9 嵌套 Nesting ★★★★
- **实现**：L1 允许 Clip 的 `assetID` 换成 `nestedSequenceID`（或新增引用联合类型）——
  破坏性变更，走 ADR。递归防线：嵌套深度上限（如 8），嵌套环检测在建引用时校验。
- **L2**：AssetResolver 递归解析：嵌套片段先解析成子 `CompositionPlan`，再作为一段合入
  父级。v0 不做嵌套内时间轴实时展开编辑，只做"进去编辑"模态。
- 排期后置到 Compositor 稳定之后（M6），因为它依赖 plan 递归组合。

### 1.10 代理 Proxy ⛔ 已取消
- 人类决定不做代理流程。预览直接读原素材；4K/8K 性能问题改用后续的预览降采样或缓存策略
  解决，不再引入双路径 resolver 与 proxy 生成/回链。

---

## 二、视觉处理与合成

前置事实：**这一整节都卡在同一个地基上——Compositor**。L2 已定义 `Compositor`/`RenderGraph`
协议但未实现。先把 M3（Metal 自定义合成器）做出来，2.x 才有落点。

| # | 功能 | 现状 | 难度 |
|---|---|---|---|
| 2.1 | 关键帧动画（位置/缩放/旋转/不透明度） | ✅ `Clip.animation` + 逐帧 Metal 求值 | — |
| 2.2 | 贝塞尔缓动曲线 | ✅ 预设 linear/easeIn/easeOut/easeInOut；自由手柄后置 | — |
| 2.3 | 基础调色（色轮/曲线/色相-饱和曲线） | ✅ `ClipColorGrade` + Metal 色彩链；色轮/曲线 UI 后置 | — |
| 2.4 | LUT 导入 | ✅ 自写 `.cube` 解析 + Metal 3D 纹理 | — |
| 2.5 | 示波器（波形/矢量图） | ✅ headless `ScopeAnalyzer`；绘制 UI 后置 | — |
| 2.6 | 二级调色（限定区域） | 部分（HSL 限定器 + 二级曝光/饱和度，Metal 着色器） | ★★★★★ |
| 2.7 | 镜头匹配 | ❌ | ★★★（依赖 2.3） |
| 2.8 | 绿幕/蓝幕抠像 | ✅ Cb/Cr 色度键 + despill | — |
| 2.9 | 遮罩 Mask | ✅ 归一化多边形 + 羽化/反转；bezier 与路径关键帧后置 | — |
| 2.10 | 运动跟踪 | 部分（Vision 人脸/矩形跟踪 → 关键帧；文字追踪跟随人脸） | ★★★★ |
| 2.11 | AI 动态抠像 | ❌ | ★★★★★ |
| 2.12 | 常速变速 | ✅ `Clip.speed` 精确分数 + `scaleTimeRange` | — |
| 2.13 | 时间重映射（Speed Ramp） | ❌ | ★★★★★（依赖 2.12） |

### 2.1 关键帧动画 ★★★★ — ✅ M5
- **实现**：`ClipAnimation` 按属性分轨（`TransformTrack`），关键帧时间用 clip 本地
  destination 时间；没有轨道的属性继续用 `Clip.transform` 的静态值。求值是纯函数，
  首尾保持、时间严格递增、scale > 0、opacity 0...1 全部在 L1 校验。
- **L2**：`MetalRenderLayer` 带 animation + clip start，compositor 在
  `request.compositionTime - clipStart` 求值，instruction 标记 `containsTweening`。
- **编辑**：split/trim/ripple 用 `windowed` 在切口插入插值关键帧；变速用 `mappingTimes`
  沿媒体时间重映射。
- **UI**：参数行与菱形按钮留到 UI pass。

### 2.2 贝塞尔缓动 ★★ — ✅ M5（预设）
- **实现**：`KeyframeEasing` 提供 linear/easeIn/easeOut/easeInOut，缓动属于区间起点关键帧。
  自由贝塞尔控制点后置；音频 ramp 用 16 段线性细分近似曲线。

### 2.3 基础调色 ★★★ — ✅ M6
- **实现**：不做双后端。调色直接进现有 fragment shader（grade → LUT → key → mask），
  避免 Core Image 与 Metal 两套实现漂移。参数是 `ClipColorGrade`：
  exposure/contrast/saturation/temperature/tint，全部有界校验。
- 数据流：Compositor 每帧采样源纹理后先调色，再做 LUT 与抠像。
- **UI**：滑杆组与色轮留到 UI pass；AI 工具入口走 `set_clip_color`（待加）。

### 2.4 LUT 导入 ★★ — ✅ M6
- **实现**：自写 `.cube` 解析器（`LUTLoader`，文件上限 8 MB、网格 2…64、仅 0…1 domain），
  一次 build 载入一张 3D 纹理，渲染器按 `LUTTable.id` 缓存。L1 只存路径、网格大小与
  强度（防注入）。应用在调色之后、抠像之前。
- UI：拖 .cube 到片段留在 UI pass。

### 2.5 示波器 ★★★ — ✅ M6（分析 API）
- **实现**：`ScopeAnalyzer` 从 BGRA 帧生成逐列亮度波形、Cb/Cr 矢量图与 luma 统计，
  纯 CPU、单帧、可测试。预览旁边的 MTKView 绘制留到 UI pass；渲染管线不动。

### 2.6 二级调色 ★★★★★
- **实现**：三步：限定器（HSL picker 生成色彩 mask）+ 形状窗口（2.9 的 bezier mask）+
  mask 相乘 → 对限定区域独立应用一组 2.3 参数。所有步骤都是 Compositor 里的一串 Metal
  pass，UI 复杂度高（吸管、mask 预览、调色分组）。放 M8。

### 2.7 镜头匹配 ★★★
- **实现**：先做统计式：对参考片段与目标片段各抽 N 帧，算 RGB/UV 直方图，求映射（直方图
  规格化/Reinhard 色彩迁移），生成一组 2.3 参数写进目标片段。后续 L3 可用 embedding 做
  "自动找相似镜头"。放 M8，等 2.3 稳定。

### 2.8 绿幕/蓝幕抠像 ★★★ — ✅ M6
- **实现**：自写 Metal chroma keyer，在 Cb/Cr 平面算色度距离 → `smoothstep` 软阈值 →
  despill 把 key 色向其余通道压低。参数：key 色、tolerance、softness、spill，全部有界。
- 转场两侧各自应用自己的 key；没有 garbage matte，用 2.9 的 mask 收边。
- **UI**：吸管取色与 alpha 预览留到 UI pass；2.11 AI 抠像仍在后置清单。

### 2.9 遮罩 Mask ★★★★ — ✅ M6（v1）
- **实现**：`ClipMask` 是归一化坐标的闭合直线多边形（3…256 点）+ 羽化 + 反转，一个 clip
  最多 16 个、ID 唯一。L2 用 `MaskRasterizer` 在 build 时 CPU 栅格化成 512² coverage，
  多个 mask 相乘（交集），GPU 只采样一张 `r8Unorm`。
- mask 在源 UV 空间采样，因此跟随 clip transform；羽化按归一化宽度，预览/导出分辨率无关。
- **后置**：bezier 手柄、路径关键帧、mask 布尔模式、可拖锚点 UI（工作量主要在 UI）。

### 2.10 运动跟踪 ★★★★
- **实现**：Vision 框架 `VNTrackObjectRequest` 逐帧跟踪矩形/点 → 输出关键帧序列 → 写成
  2.1 的位置关键帧（跟踪结果就是普通关键帧，不引入"跟踪器"运行时概念——渲染路径保持
  纯确定性，符合铁律）。离线批处理，进度条 UI。
- 复杂度在工程化：失败帧处理（丢失时停住并提示）、多跟踪器管理。放 M8。

### 2.11 AI 动态抠像 ★★★★★
- **实现**：L3 sidecar 跑本地模型（Apple Silicon MLX）：候选 CorridorKey（绿幕级质量，有
  MLX checkpoint）与 RobustVideoMatting（无绿幕人像）。输出逐帧 alpha matte（ProRes 4444
  或 PNG 序列）到缓存目录，L2 把 matte 作为素材参与合成。
- 关键决策点：模型分发/许可/体积需人类批准（宪法：新增依赖 + 下载都要批准）。放最后。

### 2.12 常速变速 ★★★★ — ✅ M5
- **实现**：`Clip.speed` 是 gcd 归一的正分数；`destRange.duration = sourceRange.duration / speed`，
  `Clip.init`、trim、overwrite 都校验比例。没有用浮点时间，3/2 倍速也不会累积舍入。
- **L2**：每段插入后立刻 `scaleTimeRange`（延后会移动后续段）；音频同样缩放并指定
  `.spectral` 变调算法，变速不再静音。
- **编辑**：变速保持 source 窗口，关键帧/淡化/音量自动化按媒体时间重映射；与邻居重叠或
  转场失效时拒绝。
- **UI**：速度菜单与自定义输入留到 UI pass。

### 2.13 时间重映射 ★★★★★
- **实现**：L1 速度曲线：`TimeRemap { 段: [(destTime, sourceTime, 插值)] }`——本质是
  2.1 关键帧的特例（对"源时间"打关键帧）。渲染路径两条：
  - 预览/导出：AVAssetReader 逐帧按 remap 采样（AVFoundation 的 smart render 不支持任意
    重映射），分段常速时退回 `scaleTimeRange` 快路径；
  - 帧插值（光流）v0 不做，直接相邻帧重复/丢帧，ADR 声明画质取舍。
- **参考**：AVAssetReader/Writer 逐帧管线（starkdmi 的 lossless cut gist、SO "real slow
  motion" 讨论都是这个套路）。
- 这条和"帧精确 seek/GOP smartcut"同属 AGENTS.md §7 深坑区，动手前先写 ADR。

---

## 三、音频处理

音频渲染当前走 `AVMutableComposition` 的 audio track（AVCompositionBuilder 按需创建）。
参数化音频（增益/淡化/声像）的正规载体是 `AVMutableAudioMixInputParameters`，与 2.1 的
关键帧模型天然对齐。

| # | 功能 | 现状 | 难度 |
|---|---|---|---|
| 3.1 | 轨道增益 | ✅ 片段级线性增益；轨道级总线后置 | — |
| 3.2 | 淡入淡出 | ✅ 片段头尾淡化 | — |
| 3.3 | 音量/声像关键帧 | ✅ 音量关键帧；声像后置 | — |
| 3.4 | 降噪 | ❌ | ★★★★ |
| 3.5 | 去齿音 | ❌ | ★★★ |
| 3.6 | 音频闪避（Ducking） | ✅ 模板 ducking 关键帧 | — |

### 3.1 轨道增益 ★★ — ✅ M5（片段级）
- **实现**：`ClipAudioSettings.gain` 是 0...1 线性增益，与淡化、音量自动化相乘。
  L2 写入 `AVMutableAudioMixInputParameters`。轨道级总线（Track gain）留到混音台。
  正 dB 增益需要真正的 DSP，当前不暴露。

### 3.2 淡入淡出 ★★ — ✅ M5
- **实现**：`fadeIn`/`fadeOut` 是 clip 本地 destination 时长，受 clip 时长校验。
  L2 在头尾建 volume ramp；split/trim 会同步缩短淡化，变速会按媒体时间重映射。
- **UI**：片段音频区上缘拖小三角留到 UI pass。

### 3.3 音量/声像关键帧 ★★★ — ✅ M5（音量）
- **实现**：`AudioKeyframe` 复用同一套关键帧/缓动求值，envelope 与 gain、淡化相乘。
  L2 按关键帧切分区间，每段 16 个线性 ramp。声像（pan）后置。
- 原始后续设计：AudioMix 不支持
  声像——`setVolume` 只有音量；声像走 `AVAudioEngine` 离线渲染分支（`AVAudioEnvironmentNode`
  或手动立体声 pan 系数）。v0：volume 关键帧走 AudioMix，pan 关键帧后置到离线渲染管线。

### 3.4 降噪 ★★★★
- **实现**：L3 sidecar（Python）做批处理：候选 RNNoise 级实时模型或 Demucs（质量高但慢）。
  流程：选中片段 → 请求 sidecar → 输出干净音频 WAV → 作为新 Asset 挂回（保持 source
  引用关系，可一键还原）。依赖 L3 IPC 选型（HTTP vs Unix socket，未决事项，需人类拍板）。

### 3.5 去齿音 ★★★
- **实现**：经典 DSP：频谱检测 5–8 kHz 齿音频带 + 能量阈值 → 短窗衰减。sidecar 里用
  numpy/scipy 实现（现有依赖体系内），比 3.4 简单。

### 3.6 音频闪避 ★★★
- **实现**：v0 规则式离线处理：分析人声轨包络（能量阈值 + attack/release），自动在音乐轨
  写入 3.3 的音量关键帧（结果可 undo、可手调——正好符合"AI 只出意图，引擎确定性执行"
  的铁律）。后置：sidechain 实时侧链（需实时图，后置）。

---

## 四、字幕与图形

字幕/文字在渲染侧都是"生成器片段"（generator clip）：不引用媒体文件，由 Compositor 按
参数直接画。这要求 L1 的 Clip 能表达"内容由参数定义"——挂 generator 字段，走 1.9 同批
ADR。

| # | 功能 | 现状 | 难度 |
|---|---|---|---|
| 4.1 | 文字工具与样式预设 | ❌ | ★★★ |
| 4.2 | 语音转写生成字幕 | ❌（L3 空壳已就位） | ★★ |
| 4.3 | 动态字幕 | ❌ | ★★★（依赖 4.2） |
| 4.4 | 基础图形（形状） | ❌ | ★★★ |
| 4.5 | SVG/Logo 导入 | ❌ | ★★★ |

### 4.1 文字工具 ★★★
- **实现**：L1 generator 类型 `TextContent { 文本, 字体, 字号, 颜色, 描边, 阴影, 对齐 }`；
  Compositor 用 CoreText 排版 → 画进 Metal 纹理（CATextLayer 离屏渲染更省事，注意 §7 的
  MTKView/CALayer 坑）。样式预设 = JSON 文件，存工程内 presets 目录。位置/缩放走 2.1
  关键帧 → 片头动画免费获得。

### 4.2 语音转写 ★★
- **实现**：L3 sidecar：mlx-whisper（`word_timestamps=True` 原生支持词级时间戳）或
  whisper.cpp。模型文件下载在仓库内缓存目录、经用户批准（宪法 §0 + 下载审批规矩）。
  流程：导入素材 → 后台转写 → 词级时间戳存进素材元数据 → "生成字幕"按钮把段落切成
  4.1 的文字片段放到字幕轨（走 insert 语义，天然可 undo）。
- **参考**：ml-explore/mlx-examples/whisper；rromanv/srtforge 的 cue 重建策略（42 字符
  断行规则可抄）。
- 这同时是素材语义层（护城河）的第一块真实落地：转写结果入库即可自然语言查询。

### 4.3 动态字幕 ★★★
- **实现**：词级时间戳已有（4.2），逐字/逐词出现 = 文字片段内部按当前播放时间渲染部分
  内容 + 缩放/弹跳动画（2.1 关键帧求值）。生成器参数加 `animationStyle`。纯渲染逻辑。

### 4.4 基础图形 ★★★
- **实现**：generator 类型 `ShapeContent { rect/ellipse, 填充, 描边, 圆角 }` + 2.1 关键帧
  → 形状动画。Metal 里画路径或离屏 CGContext 光栅化皆可，后者简单。

### 4.5 SVG/Logo ★★★
- **实现**：v0 只支持静态 SVG 子集（path/rect/circle/fill）→ 解析 → 光栅化为纹理素材，
  当普通图片素材挂 track。解析器不引第三方（Swift 类 SVG 子集解析自写，或经用户批准引入
  SwiftVG）。渐变/滤镜 SVG 后置。

---

## 五、输出与协作

导出依赖 M3 的 Compositor + 渲染管线（AVAssetReader 逐帧 → 效果链 → AVAssetWriter）。
纯 AVComposition passthrough（无效果）可以先走快路径。

| # | 功能 | 现状 | 难度 |
|---|---|---|---|
| 5.1 | H.264/H.265 导出 | ❌ | ★★★ |
| 5.2 | ProRes 导出 | ❌ | ★★（依赖 5.1） |
| 5.3 | DNxHD/中间码 | ❌ | ★★★★ |
| 5.4 | 自定义分辨率/帧率/码率 | 部分（平台预设/自定义导出参数） | ★★ |
| 5.5 | 一键发布社交平台 | ❌ | ★★（但放最后） |
| 5.6 | 代理流程输出回链 | ⛔ 已取消（随 1.10） | — |

### 5.1 H.264/H.265 导出 ★★★
- **实现**：`CompositionPlan` → 逐帧渲染管线：`AVAssetReaderVideoCompositionOutput`（或
  自定义 compositor）取帧 → 效果链 → `AVAssetWriter` 输入（`AVVideoCodecType.h264/hevc`）。
  音频：reader 侧 `AVAssetReaderOutput` 收 PCM → `AVAssetWriter` 音频输入（或复用
  composition 直接 passthrough，无音频效果时）。进度 UI + 取消。
- **参考**：VideoIO（MetalPetal）的 export 封装；AVAssetReader/Writer 帧率控制套路（SO
  16911067）。

### 5.2 ProRes ★★
- **实现**：5.1 管线换 `AVVideoCodecType.proRes422 / .proRes4444 / .proRes422HQ`，注意
  ProRes 4444 带 alpha（抠像半成品导出刚需）。macOS 原生支持，零额外依赖。

### 5.3 DNxHD ★★★★
- **实现**：AVFoundation 不支持 DNx——**必须引 FFmpeg**（CLI 调子进程即可，不链接库），
  这是宪法未决事项，需要人类批准 + ADR。v0 可以先只支持 ProRes 覆盖专业中间码场景，
  DNxHD 单独立项。

### 5.4 自定义分辨率/帧率/码率 ★★
- **实现**：L1 Sequence 加 `renderWidth/renderHeight/renderFrameRate`（或 Project 级），
  比例约束放开（9:16、1:1 任意）；Compositor 输出尺寸按此缩放；`AVAssetWriter` 的
  `AVVideoCompressionPropertiesKey` 设 `AVVideoAverageBitRateKey`。竖屏时 UI 预览比例联动。

### 5.5 一键发布 ★★
- **实现**：技术上是"导出 + 上传脚本"，但社交平台 API 各自要开发者账号/审核，且常变。
  建议：v0 只做"平台预设导出"（抖音/小红书/YouTube 的分辨率+码率预设一键选），真上传
  放最后甚至砍掉。这个优先级判断写进计划请人类确认。

### 5.6 代理回链导出 ⛔ 已取消
- 随 1.10 一起取消。导出始终使用原素材，不存在 proxy 回链步骤。

---

## 六、实施路线图

按依赖关系排序，不是按清单顺序。每个里程碑出口条件：全量回归绿 + L1 覆盖 ≥90% + ADR（如需）。
人类已确认执行顺序：先把剪辑/渲染功能做完，**UI 与 agent 接线最后**。

### M1 剪辑工具补全（无破坏性变更）— ✅ 已完成（2026-12-09）
1.5 滑动、1.6 滑移、1.3 剃刀、1.2 轨道高度、1.8 序列时间点标记已完成；1.7 三/四点
（源监视器 UI）留待后续，底层 insert/overwrite/trim 已具备。
**出口**：L1 155 个测试（含 M1 用例）、行覆盖 97%；AppUI 31 个模型测试；demo 可直接操作。

### M2 多轨道 + 工程模型 v2 — ✅ 已完成（2026-12-09）
1.1 多轨道（顶层优先视频合成、多音轨混音、轨道增删）、轨道名称与静音/隐藏/锁定、
v1→v2 JSON 迁移（ADR 0007）。
**出口**：多轨播放预览、锁定轨道拒绝编辑、v1 工程可加载为 v2。

### M3 AI 工具层 — ✅ 已完成（2026-12-09）
`packages/EditTools`：13 个工具（get/insert/overwrite/ripple/trim/split/slide/slip/
marker/track）、`expected_timeline_version`、plan 原子回滚、结构化错误、生成 ID 回传；
`docs/spec/agent-tools.yaml` 升到 v2（ADR 0008）。
**出口**：版本冲突、非法参数、锁定轨道、plan 回滚全部有测试；引擎可接收/返回 JSON。
**未做**：MCP/HTTP transport 仍取决于 IPC 选型；导出工具与 agent 接线后置。

### M4.0 输出成片 — ✅ 已完成（2026-12-10）
5.1 H.264/HEVC 导出、5.2 ProRes、5.4 分辨率/帧率/平台预设、内嵌原声、轨道标志保持、
`.mnle` 工程保存/打开、`nle-export` 验证 CLI（ADR 0009）。
**出口**：真实素材导出 1920×1080/30fps MP4；`.mnle` 可重开；静音素材不产生空音轨；
缺失素材可报告；全量回归绿。

### M4.1 Compositor + 转场/变换 — ✅ 已完成（2026-12-10）
分层 Metal `AVVideoCompositing`、每轨一层、变换/透明度/混合模式、叠化/擦除/滑动转场、
转场按出点 handle 自动截短、预览与导出共用同一渲染图（ADR 0010）。
**出口**：画中画 + 转场导出通过真实像素断言；预览与导出共用 `MetalVideoCompositor`。
**未做**：转场中的片段变换、转场源旋转、音频交叉淡化、关键帧/变速。

### M5 关键帧 + 常速变速 + 音频参数 — ✅ 已完成（2026-12-10）
2.1 关键帧、2.2 缓动、2.12 常速变速、3.1 片段增益、3.2 淡化、3.3 音量关键帧。
`Clip.speed` / `Clip.animation` / `Clip.audio` 为加法字段，schema 仍为 v2；
split/trim/ripple 窗口化关键帧与淡化，变速按媒体时间重映射（ADR 0011）。
`nle-export --project` 可重放保存的 `.mnle`，M5 demo 含 1.5x 变速、缩放/透明度动画、
音频淡入淡出。
**出口**：真实视频导出 5.33s/1080p（8s 素材 1.5x）；关键帧像素断言、音频 RMS 包络断言、
预览/导出共用 `MetalVideoCompositor` 与 `AVAudioMix`；L1 216 测试、L2 49 测试、全量回归绿。
**未做**：任意速度曲线、倒放音频、自由贝塞尔手柄、轨道级增益与声像、转场音频交叉淡化、
M5 字段的 AI tool 入口。

### M6 调色与抠像
2.3 色彩链、2.4 LUT、2.5 示波器、2.8 色键、2.9 遮罩。
**出口**：绿幕合成 + 基础调色在预览和导出中一致。
**结果**：`ClipColorGrade`/`ClipLUT`/`ClipChromaKey`/`ClipMask` 落地为 schema v2 的
加法字段；一条 Metal 链（grade → LUT → key → mask）同时服务预览与导出；`.cube`
自写解析；多边形遮罩 CPU 栅格化；`ScopeAnalyzer` headless 波形/矢量图；演示
`tools/.cache/m6-demo.mp4`（1080p，4s）验证白卡、红卡、遮罩琥珀块与 LUT 后的蓝底。
**测试**：L1 235、L2 78、EditTools 11、AppUI 33；L1 行覆盖 96.0%；SwiftLint 0 违规。
**未做**：色轮/曲线 UI、示波器绘制、bezier 遮罩与路径关键帧、二级调色、HDR 策略。

### M6.1 M4–M6 字段的 AI 工具面 — ✅ 已完成（2026-12-10）
`docs/spec/agent-tools.yaml` 升到 v3，新增 10 个 `set_clip_*` 工具：
transform / blend_mode / transition / speed / animation / audio / color / lut /
chroma_key / masks。`get_timeline` 直接返回含全部渲染字段的工程 JSON，无需新读取工具。
**出口**：每个工具都有 typed args、snake_case JSON 契约、null/[] 清除语义、单测；
`set_clip_masks` 拒绝 <3 点多边形、`set_clip_speed` 重写 destination 时长、
transition 无邻接片段返回 `invariant_violation`；agent system prompt
（`services/agent/prompts/system.md`）列出全部 23 个工具与不变量摘要，Python 测试检查
prompt 与 schema 不漂移。`nle-tools` CLI 可把 call/plan 应用到工程 JSON。
**演示**：用工具 plan 改 `m6-demo` 工程（色键 tolerance、背景 exposure/scale、清除 LUT），
导出 `tools/.cache/m6-tools-demo.mp4`；背景像素从 `(21,22,169)` 变为 `(7,97,253)`，
前景白卡/红卡不变。EditTools 27 个测试。

### UI 重做（Resolve 式三页编辑器）— ✅ 已完成（2026-12-10）
参考 DaVinci Resolve 的空间语法，不做假功能：
- 底部页面切换：剪辑 / 调色 / 交付；工程浏览器管理最近 `.mnle`。
- 剪辑页：媒体池缩略图、播放器时间码传输条、五分区检查器、时间轴 v2
  （轨道头 M/L/H、真实缩略图/音频峰值、缩放/滚动、吸附、效果角标）。
- 调色页：片段条、色温/色调色轮、真实效果链、`FrameSampler` + `ScopeAnalyzer`
  驱动的波形/矢量图。
- 交付页：平台预设、进度/取消、导出历史。
- AI 面板壳：明确标注 L4 未连接，发送禁用，不做假对话。
**出口**：AppUI 46 测试、RenderPipeline 79（含 FrameSampler）、SwiftLint 0；
xcodebuild app test 通过；ADR 0013（UI 架构）、ADR 0014（Unix socket + 仓库内 sidecar）。
**未做**：标题/特效库、Fusion/Fairlight/多机位、节点图、lift/gamma/gain、持久渲染队列、
真实音频表、L4 接线。

### UI 可视化操作（剪映式图标与直接操作）— ✅ 已完成（2026-12-10）
- 顶部/时间轴改为图标 + 中文标签工具条：导入、分割、删除、撤销/重做、标记、帮助、
  变速、动画、调色、抠像、遮罩、转场、导出。
- 预览区包围框：拖动移动、四角缩放、顶部旋转，带中轴吸附线；一次手势一条 undo。
- 时间轴：选中片段显示修剪手柄，拖动边缘修剪；普通拖动即移动，Shift/Option 滑移；
  右键菜单（分割/删除/变速/动画/调色/抠像/遮罩/音频）；媒体池拖放到轨道插入。
- 抠像面板加入系统屏幕取色；遮罩独立成 tab。
- 首次引导 3 步、帮助页（快捷键 + 功能地图 + 未实现清单）、空时间轴提示。
- 播放器去掉内嵌控制条，统一用自定义传输条，避免与预览拖拽冲突。
**出口**：AppUI 54 测试（含离屏时间轴/预览包围框快照）、SwiftLint 0、xcodebuild app test 通过。
**未做**：关键帧画布/曲线编辑、文字/贴纸/特效库、音频表、持久渲染队列。

### 音频页 / 手动关键帧 / 防抖 — ✅ 已完成（2026-12-10）
- 新增独立「音频」页：左侧音轨列表（静音/添加音轨）、中间播放器、右侧混音
  （原声开关 + 增益/淡化/音量关键帧）、底部全宽时间轴；L1 新增
  `settingClipAudioMode`。
- 播放时播放头由 30Hz 定时器跟随 AVPlayer，超出可视区自动滚动时间轴。
- 动画 tab 增加手动 K 帧：任意可动画属性在播放头打帧、删除、选择、改缓动；
  曲线画布可拖点改时间和值，一次拖动一条 undo。
- 「画面防抖」：Vision 平移配准采样帧，平滑后生成 positionX/Y 关键帧，可 undo。
- 调色页改为参考图布局：顶部片段条/监视器/效果链，底部分割为一级调色与示波器。
**出口**：AppUI 57 测试、L1 237 测试、SwiftLint 0、xcodebuild app test 通过。
**未做**：文字/贴纸（需要 generator clip 模型与文字渲染）、真实音频电平表、
持久渲染队列。

### 图片 / 贴纸 / 可编辑文字 — ✅ 已完成（2026-12-12）
- L1 新增 `ClipSourceKind`（video/image/text）与 `ClipText`（内容/字体/字号/颜色/
  对齐/描边/背景），schema v2 加法字段，无迁移。
- L2 新增静态图层：图片一次载入 CGImage（保留 alpha），文字用 CoreText 按渲染尺寸
  栅格化；两者复用同一 Metal 调色/键控/遮罩/关键帧链路。AVFoundation 需要视频轨，
  因此自动生成并缓存 1 秒黑色基底轨覆盖整条时间轴（ADR 0015）。
- 图片/贴纸默认 3 秒，可拖边缘任意延长；文字插入后仍可改内容/样式。
- 内置 Twemoji 贴纸子集（CC-BY 4.0，约 0.4 MB）+ 导入 PNG。
**出口**：图片-only 导出、透明 PNG alpha、文字导出、方向性像素测试通过；
L1 242、L2 84、AppUI 63 测试；SwiftLint 0；xcodebuild app test 通过。
**未做**：转场不支持静帧之间、标题模板/特效库、逐字动画。

### 静帧转场 / 静帧变速 / 工具链 v4 — ✅ 已完成（2026-12-12）
- 剪辑页布局改为“上排媒体池+监视器+属性，下排通栏时间轴”，媒体池不再占满整列。
- 静帧/文字支持转场（两侧都可走现有 Metal transition shader，图片作为纹理）；
  支持常速变速；时间轴工具条新增「延长 +60s」。
- `agent-tools.yaml` 升到 v4，新增 `insert_still_clip`、`insert_text_clip`、
  `set_clip_text`；prompt 同步 26 个工具。
**出口**：静帧 crossDissolve 像素测试通过；EditTools 31 测试；L2 85；AppUI 63。
**未做**：转场期间的片段变换、标题模板/逐字动画、持久渲染队列。
**未做**：MCP/HTTP transport、agent 的 LLM 工具循环接线、UI 检查器。

### M7 嵌套序列 — ✅ 已完成（2026-12-12）
- L1：`ClipSourceKind.sequence` + `Clip.nestedSequenceID`；项目级校验引用存在、无环、
  深度 ≤ 8、窗口不超出子序列；`Sequence.duration` 与 `Project.rootSequenceID`。
  schema 升到 v3（v1/v2 自动升级，无结构迁移）。
- L2：`CompositionPlan.make(sequence:in:)` 递归展开子序列；子视频轨按原 z 顺序插入父轨
  位置，子音频轨/内嵌音频并入父级；窗口裁剪会窗口化关键帧与音量自动化，落在窗口外的
  转场自动丢弃。
- App：媒体池「序列」区（新建/插入/打开）、时间轴双击嵌套片段进入、面包屑返回、
  嵌套片段专属检查器（进入子序列/静音/窗口信息）、拖边缘按子序列时长裁剪。
- 边界（已在 ADR 0016 写明）：嵌套片段本身不支持变换/变速/转场/调色；子序列内可以。
**出口**：`tools/.cache/m7-demo.mp4`（主序列 = 两个嵌套序列，含子序列内叠化与多层抠像，
6 秒）；L1 259、L2 92、AppUI 70、EditTools 31；SwiftLint 0；xcodebuild app test 通过。
**未做**：嵌套片段本身的组变换/转场、嵌套序列工具 API（等 L3/L4 agent 设计）。

### P1 自动踩点混剪（AutoEdit）— ✅ 已完成（2026-12-12）
工具层之后补上规划层与评估层：`CreativeBrief` 参数化创意，`EditPlan` 只描述选段/顺序/节奏，
由确定性编译器落成工程；评估器只读时间线与节拍网格，输出带版本号的 `EditScore`
（技术硬 gate + 节拍对齐 + 按风格条件化的节奏拟合），搜索循环做候选 → 评分 → 精炼。
节拍检测用 AVFoundation + vDSP（直接周期/相位搜索），不引 librosa、不下载模型。
**出口**：`tools/.cache/p1-demo.mp4`（128 BPM、15 秒、1920×1080；4 个候选，对齐 1.00，
节奏拟合 0.99，2 次合并精炼；导出探测时长为 15.0s、抽样帧非黑）；同时产出
`p1-demo.mnle`（V1 蒙太奇 + A1 音乐 + 21 个切点标记）与 `p1-demo-report.json`。
L1 259、L2 92、AppUI 70、EditTools 42、AutoEdit 24；SwiftLint 0；xcodebuild app test 通过。
**未做**：语义评分/转写驱动/B-roll 检索（P2）、LLM planner 与应用内入口（P3）、
把计划应用到已有时间线（需要 `create_sequence` 工具）、变速/自由节拍。

### P2 语义层（口播粗剪 + B-roll）— ✅ 已完成（2026-12-12）
- L3 `services/semantic`：PyAV 解码、faster-whisper small（VAD + 词级时间戳）、
  直方图场景检测、Chinese-CLIP ViT-B/16 图像/文本嵌入、按指纹缓存、暴力余弦检索、
  Unix domain socket JSON 行协议；模型权重放在 `tools/.cache/semantic`。
- 镜头替换说明：SigLIP2 官方 checkpoint 是卷积 patch embedding，transformers 4.50
  的 `Siglip2Model` 是线性层，加载会静默重初始化视觉塔；改用中文检索更强的
  Chinese-CLIP（ADR 0018）。
- AutoEdit：`SemanticClient`/`SemanticSidecar`、`NarrativePlanner`（按标点和停顿切句、
  去废词、窗口裁剪、B-roll 居中覆盖）、`NarrativeCompiler`（V2 B-roll 叠在 V1 口播上）、
  `NarrativeScore`（转写覆盖率 / 视觉相关度）、`nle-narrative` CLI。
- **出口**：`tools/.cache/p2-demo.mp4`（19.3s 口播 → 13.9s 成片；8 个口播镜头、7 个
  B-roll，覆盖率 1.00、相关度 0.70、cos 0.39；导出探测通过）。色词查询命中对应
  p1 颜色片段；工程 `p2-demo.mnle` 与报告 `p2-demo-report.json`。
  AutoEdit 33、semantic 13、EditTools 42、L1 259、L2 92、AppUI 70；SwiftLint 0。
- **未做**：字幕 burn-in、面向 LLM 的画面抽帧、应用内入口、LanceDB、多人/多口播素材。

### P3 规划层（厂商预设 + 云 planner + App AI 面板）— ✅ 已完成（2026-12-12）
- `services/agent`：Unix socket JSON；OpenAI / Anthropic / DeepSeek / Gemini /
  自定义兼容端点；模型与 base URL 可改；key 按请求传入、不落盘。
- 视觉：sidecar 自己用 PyAV 抽 storyboard 帧（不外传帧），按厂商格式内联给视觉模型；
  可关闭图片走纯文本端点。
- 计划契约：严格 JSON（asset_id / source_in_seconds / duration_seconds / music），
  校验素材存在、源区间、总时长；失败重试一次，再失败明确报错。
- 本地 fallback：`ThemeMontagePlanner` 用 Chinese-CLIP 按主题选镜头，无 key 可用。
- App：AI 面板选择厂商、填主题/风格/节奏/时长 → 生成 → 显示候选评分 → 应用到时间轴；
  设置页厂商预设 + Keychain key；应用是一步 undo，不静默落盘。
- **出口**：`tools/.cache/p3-demo.mp4`（本地主题规划，15s、20 镜、pacing 0.93、gate/探测通过）；
  `p3-demo.mnle` + `p3-demo-report.json`。云端链路用本地假 OpenAI 端点验证：
  storyboard 2 帧、计划返回、编译导出、pacing gate 正常拦截坏计划。
  AutoEdit 39、AppUI 72、agent pytest 23；SwiftLint 0；xcodebuild app test 通过。
- **未做**：流式输出、token 统计、把计划应用到已有时间线（缺 `create_sequence` 工具）、
  多候选搜索、字幕 burn-in。

### P4 内容模板与独立 AI 对话页 — ✅ 已完成（2026-12-12）
- 模板是数据计划，不是渲染分支：`TemplatePlan`（口播/画面/文字/音乐/总时长）由
  `TemplateCompiler` 落成普通 V1/V2/文字/音频片段。
- 测评模板：片头（标题 + 主播名字条）→ 按句铺照片/相机视频 → 片尾；照片按宽高比
  满屏 fill，默认 Ken Burns；文字与运镜全部是普通关键帧。
- Vlog 模板：BeatAnalyzer 节拍切点（fastCut 1 拍、moderate 2 拍、slowBurn 4 拍）、
  音乐、片头/片尾。
- 评分：`TemplateScore`（画面覆盖、片头片尾、技术项），gate 覆盖 ≥0.8。
- App：新增独立「AI 对话」页（第五页），工具栏 AI 直接进入；对话历史、生成阶段、
  候选摘要、应用（一步 undo）。设置页仍用厂商预设 + Keychain。
- **出口**：`p4-review-demo.mp4`（18.5s、8 口播镜头、9 个 B-roll、3 个文字层、
  覆盖 1.00、照片四角非黑）；`p4-vlog-demo.mp4`（12s、11 镜、128 BPM 卡点）。
  AutoEdit 48、AppUI 79；SwiftLint 0；xcodebuild app test 通过。
- App 路径验证：测评生成 18s、覆盖 1.00 → `p4-app-demo.mp4`；Vlog 导入音乐 + 逐字标题
  生成 10s、9 镜 → `p4-app-vlog-demo.mp4`。教程/访谈模板、照片填充切换、逐字标题、
  App 音频导入已完成。

### P5 模板补齐、口播字幕、重剪与自动保存 — ✅ 已完成（2026-12-13）
- 宣传片模板 `promo`：无口播，纯卡点画面 + 标题 + 可选宣传语 + 片尾；音乐 gain 0.9。
- 口播字幕：从 SpeechCutter 的句子生成 `文字 · subtitle` 轨，按标点/长度切行（≤16 字），
  时间按字数分配，`positionY=-0.36`、48% 黑底；普通文字片段直接烧录进导出。
- 音乐 ducking：在有口播和音乐时给音乐片段写音量关键帧（口播区间 0.4、150/200ms 斜坡），
  用户可在音频检查器里继续编辑。
- App：模板页新增宣传片/宣传语/字幕/ducking 开关；侧栏「只重剪这一段」对选中 B-roll
  换下一个同类素材，保留时间窗与效果，一步 undo，口播/文字轨受保护。
- 自动保存：编辑视图每 5 秒写 `Application Support/MultimodalNLE/Recovery/autosave.mnle`，
  工程浏览器可恢复；显式保存会清掉恢复文件，绝不覆盖用户工程。
- CLI：`nle-template --tagline/--subtitles/--no-duck`，模板参数支持 promo/tutorial/interview。
- **出口**：AutoEdit 48、AppUI 79 测试；SwiftLint 0；xcodebuild app test 通过。
- **未做**：用户自定义/多模板组合、风格迁移、应用到已有时间线、教程语义步骤、多人访谈、
  词级字幕/SRT、持久渲染队列。

### P6 工作流整合与色彩扩展 — ✅ 已完成（2026-12-13）
- 应用到已有时间线：模板/自由主题候选可“追加到当前时间线”，按当前序列时长偏移、
  重建 clip ID、视频轨置顶、音频轨追加，整体一步 undo。
- 自定义模板：`TemplatePreset` 保存模板/标题/主播/宣传语/风格/节奏/时长/逐字/字幕/
  ducking，UserDefaults 持久化，AI 页面“我的模板”一键切换与删除。
- 持久导出队列：`RenderJob` 可编码并持久化；交付页可加入队列、开始队列；重启后
  未完成任务标记为失败并给出原因，不会假装续跑。
- 素材重链：加载缺失素材时媒体池显示“缺失素材”，逐个重新链接，片段/效果不变。
- 教程步骤改为文本标记（首先/然后/接下来/最后）优先，否则每 3 句兜底。
- 逐字标题支持显式换行、上限 32 字。
- L1 调色新增 lift/gamma/gain（`ColorGradeRGB`，JSON 可省略中性值），Metal 着色器
  与 `set_clip_color` 同步；调色页新增 9 个 RGB 滑杆和“匹配上一镜”（曝光+通道增益，
  有界、可继续编辑）。
- **出口**：L1 260、RenderPipeline 97、AutoEdit 51、AppUI 83；SwiftLint 0；
  xcodebuild app test 通过；ADR 0021。
- **未做**：速度曲线/倒放/冻结、bezier/逐帧遮罩、真正二级限定器与色轮、风格迁移、
  多机位/说话人分离/场景人物识别、LanceDB、LLM 流式输出/token 统计、花字/商店、
  Developer ID 签名/公证、CI 远端实际运行。

### P7 时间效果与平滑遮罩 — ✅ 已完成（2026-12-13）
- 速度曲线：预设“慢→快/快→慢”加一个 5 点可拖拽曲线编辑器；任意采样倍率拆成
  普通片段，源/目标窗口和总时长不变，整段 undo；关键帧/音量窗口化沿用 split 语义。
- 冻结帧：FrameSampler 取播放头帧 → PNG → 图片片段，时长可选 1/2/3/5 秒，
  保留在普通时间线上，可继续裁剪/调色/删除。
- 倒放：AVAssetImageGenerator 按目标帧率从后向前取帧，音频用 AVAssetReader
  读 PCM、按帧倒序写 WAV，最后 AVMutableComposition 合成；保留源显示分辨率
  （含竖屏/4K），替换原片段并保留时间窗/效果。
- 贝塞尔遮罩：`MaskPoint` 增加 in/out 手柄；渲染器展开三次曲线。检查器有形状
  编辑器，可拖顶点、生成并拖动手柄；`smoothing` 仍可做额外角切。
- **出口**：L1 262、RenderPipeline 99、AppUI 88、AutoEdit 51、EditTools 42；
  SwiftLint 0；xcodebuild app test 通过。
- **未做**：逐帧遮罩路径动画（关键帧化路径）、真实音频表。

### M8 L3 语义层：字幕与智能素材
4.1 文字工具、4.3 动态字幕、4.4 形状、4.5 SVG（4.2 转写已在 P2 完成）。
同时落地工具层的 L3 查询工具（"找到他说到 XX 的片段"）。
**前置决策**：L3 IPC 已定（ADR 0014，Unix domain socket）；whisper-small 已获准下载。
**出口**：导入 → 自动转写 → 一键上字幕全链路（P5 已做句级字幕；词级/样式/SRT 待补）。

### M9 高级项（按需排序）
2.6 二级调色、2.7 镜头匹配、2.10 运动跟踪、3.4 降噪、3.5 去齿音、3.6 闪避、
2.13 时间重映射（先 ADR）、2.11 AI 抠像（先批准模型分发）、5.5 发布预设。

---

## 七、需要人类拍板的决策点

| 决策 | 影响项 | 建议时机 |
|---|---|---|
| 是否引入 FFmpeg（子进程） | 5.3 DNxHD、未来 smartcut | 仅 DNxHD 需要，可推迟；M4.0/M4.1 不需要 |
| L3 IPC 选型（HTTP vs Unix socket） | 4.2 转写、3.4 降噪、M8 全部 | M8 之前 |
| AI 模型分发方式（体积/许可/下载审批） | 2.11 AI 抠像、4.2 whisper 模型 | 对应功能立项时 |
| 5.5 真上传 vs 仅导出预设 | 5.5 | 随时，可砍 |

## 八、宪法约束 reminders（写在这里防止后面忘）

- 每个功能 = spec 对齐 → 失败测试 → 实现 → 全量回归；L1 PR 无测试直接拒绝。
- 动 L1 模型/序列化 = 更新 spec → 迁移 → ADR → 人类批准（M2 是第一个大窗口）。
- AI 永远只输出编辑意图，渲染路径保持确定性；跟踪/AI 结果一律落成普通关键帧或素材。
- 关键帧求值、时间重映射求值必须是纯函数，落 L1 或 L2 纯层，可独立单测。
- 新第三方依赖（FFmpeg、whisper 绑定、SVG 库）都要 ADR + 批准。
