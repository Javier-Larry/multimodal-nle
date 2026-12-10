# NLE 功能差距计划

对照用户给出的完整 NLE 功能清单，逐项盘点现状、评估难度、给出实现方式。
仓库现状以 AGENTS.md §0 为准：L1 时间基元 + 模型 v2（多轨、轨道标志、内嵌原声）、四种编辑
（insert/overwrite/ripple/trim）、剃刀/滑动/滑移、序列标记、undo/redo、L2 AVFoundation
播放预览、视频导入、H.264/HEVC/ProRes 导出、平台预设、`.mnle` 工程保存/打开已完成；
Metal Compositor、转场/关键帧/调色、L3/L4、UI/agent 接线未实现。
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
| 1.9 | 嵌套（序列打包为片段） | ❌ | ★★★★ |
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
| 2.1 | 关键帧动画（位置/缩放/旋转/不透明度） | ❌ | ★★★★ |
| 2.2 | 贝塞尔缓动曲线 | ❌ | ★★（依赖 2.1） |
| 2.3 | 基础调色（色轮/曲线/色相-饱和曲线） | ❌ | ★★★ |
| 2.4 | LUT 导入 | ❌ | ★★（依赖 2.3） |
| 2.5 | 示波器（波形/矢量图） | ❌ | ★★★（依赖 2.3） |
| 2.6 | 二级调色（限定区域） | ❌ | ★★★★★ |
| 2.7 | 镜头匹配 | ❌ | ★★★（依赖 2.3） |
| 2.8 | 绿幕/蓝幕抠像 | ❌ | ★★★ |
| 2.9 | 遮罩 Mask | ❌ | ★★★★ |
| 2.10 | 运动跟踪 | ❌ | ★★★★ |
| 2.11 | AI 动态抠像 | ❌ | ★★★★★ |
| 2.12 | 常速变速 | ❌ | ★★★★ |
| 2.13 | 时间重映射（Speed Ramp） | ❌ | ★★★★★（依赖 2.12） |

### 2.1 关键帧动画 ★★★★
- **实现**：
  1. L1：`AnimatedParameter`——`(时间: RationalTime, 值: Double, 插值: Interpolation)` 有序
     数组，值语义。约束落在 L1 是**参数与时间的模型**，不是渲染；每个 Clip 挂 transform
     参数组（position x/y、scale、rotation、opacity）。JSON schema 走 v2（同 1.1 的迁移窗口，
     一次 ADR 带走，避免反复迁移）。
  2. 求值：`AnimatedParameter.value(at:)` 纯函数 + 单测（首尾钳制、同帧双关键帧、乱序拒绝）。
  3. L2：Compositor 里把参数求值结果转成 `CATransform3D`/alpha 应用到每段。
  4. 宪法约束：effect 是节点图，v1 只支持线性参数链——transform 参数链就是第一条链，
     结构上预留 `EffectNode` 枚举即可。
- **UI**：片段右键"显示关键帧"→ 片段条上出现参数行；检查器面板加参数 + 菱形打点按钮。
- **参考**：MetalPetal/VideoIO 的 VideoComposition 封装（custom compositor 接口很干净）。

### 2.2 贝塞尔缓动 ★★
- **实现**：`Interpolation` 枚举加 `.bezier(in:out:)`（控制点归一化 0–1）。求值保持纯函数、
  可单测（缓入缓出的数值用已知的 ease 标准值断言）。UI：关键帧右键选预设（线性/缓入/
  缓出/缓入缓出），自由拖手柄后置。

### 2.3 基础调色 ★★★
- **实现**：效果链 v1 第二条线性链：`ColorEffect { exposure, contrast, saturation,
  temperature, tint }`。两个后端：
  - 快路径：Core Image（`CIExposureAdjust` 等）直接可用，先跑通；
  - 正路径：一个自写 Metal 色彩 kernel（最终要统一到一个 kernel，避免 CI 与 Metal 双实现漂移）。
- 数据流：Compositor 每帧输出 CVPixelBuffer → 色彩 kernel → 输出。参数全部走 2.1 的关键帧。
- **UI**：简单检查器：滑杆组（色轮后置，色轮 UI 本身工作量不小）。

### 2.4 LUT 导入 ★★
- **实现**：`.cube` 解析器（纯文本格式，自写 ~200 行，不引第三方）→ `CIColorCube` /
  Metal 3D 纹理。L1 只存 LUT 文件路径 + 校验 size（防注入：限制文件大小与网格维度）。
  应用在色彩链末端（或作为独立节点）。UI：拖 .cube 到片段。

### 2.5 示波器 ★★★
- **实现**：从预览管线取当前帧 → Metal compute kernel 按列下采样累计亮度分布（波形图）/
  UV 色度分布（矢量图）→ MTKView 自绘。挂在预览旁边，开关控制。纯读取，不动模型。
- **参考**：Harbeth（eerimoq）里有现成 Metal 直方图 kernel 思路可借鉴。

### 2.6 二级调色 ★★★★★
- **实现**：三步：限定器（HSL picker 生成色彩 mask）+ 形状窗口（2.9 的 bezier mask）+
  mask 相乘 → 对限定区域独立应用一组 2.3 参数。所有步骤都是 Compositor 里的一串 Metal
  pass，UI 复杂度高（吸管、mask 预览、调色分组）。放 M8。

### 2.7 镜头匹配 ★★★
- **实现**：先做统计式：对参考片段与目标片段各抽 N 帧，算 RGB/UV 直方图，求映射（直方图
  规格化/Reinhard 色彩迁移），生成一组 2.3 参数写进目标片段。后续 L3 可用 embedding 做
  "自动找相似镜头"。放 M8，等 2.3 稳定。

### 2.8 绿幕/蓝幕抠像 ★★★
- **实现**：
  1. v1：自写 Metal chroma keyer（UV 平面里算色度距离 → alpha 软阈值 → despill 收边），
     Apple 官方有 "Applying a Chroma Key Effect"（CoreImage）可做对照验证；Harbeth 的
     `C7ChromaKey` 是参考实现。
  2. 参数：key 色、容差、边缘软化、spill 抑制强度；吸管取色。
  3. 后置：AI 抠像（2.11）做复杂背景。
- **UI**：效果检查器页 + 预览叠 alpha 通道开关。

### 2.9 遮罩 Mask ★★★★
- **实现**：L1 模型：`Mask { bezier 路径点集（归一化坐标）, 羽化, 反转 }`，挂在 Clip 上，
  支持多个。路径坐标可打关键帧（2.1 基建直接复用）。Compositor：路径 → Metal/CI 生成
  alpha mask → 与色度 key 或上一级 alpha 相乘。
- UI：预览区叠加可拖锚点的编辑层（CanvasKit 式自绘，工作量主要在 UI）。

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

### 2.12 常速变速 ★★★★
- **实现**：L1 `Clip.speed: RationalTime`（num/den，如 1/2=半速）。时间模型影响：
  destRange 时长 = sourceRange 时长 × speed 倒数——clip 构造校验跟着改，破坏性变更走 ADR。
  音频处理：变速时音频 v0 直接静音（音频变速拉伸是独立难题，ADR 里明确声明）。
- **L2**：`CompositionPlan` 段映射改为 dest→source 的线性映射；AVFoundation 侧用
  `AVMutableComposition` 的 `scaleTimeRange`（常速它做得对）。
- **UI**：片段速度菜单（25%/50%/100%/200%/自定义）。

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
| 3.1 | 轨道增益 | ❌ | ★★ |
| 3.2 | 淡入淡出 | ❌ | ★★ |
| 3.3 | 音量/声像关键帧 | ❌ | ★★★（依赖 2.1） |
| 3.4 | 降噪 | ❌ | ★★★★ |
| 3.5 | 去齿音 | ❌ | ★★★ |
| 3.6 | 音频闪避（Ducking） | ❌ | ★★★ |

### 3.1 轨道增益 ★★
- **实现**：L1 `Track.gain: Double`（线性，dB 换算在 UI 层做）。L2：为每条音频轨建
  `AVMutableAudioMixInputParameters`，`setVolume(_:at:.zero)`。

### 3.2 淡入淡出 ★★
- **实现**：L1 `Clip.audioFade { in: RationalTime, out: RationalTime }`（长度受 clip 时长
  校验）。L2：`setVolume(at:)` 两三个点 + `AVAudioMix` 的线性 ramp 即可。UI：片段音频区
  上缘拖出小三角（业界惯例交互）。

### 3.3 音量/声像关键帧 ★★★
- **实现**：复用 2.1 的 `AnimatedParameter`，参数名换成 volume/pan。L2：AudioMix 不支持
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
| 5.4 | 自定义分辨率/帧率/码率 | ❌ | ★★ |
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

### M4.1 Compositor + 转场/变换（下一步）
Metal 自定义合成器（`Compositor` 协议第一个真后端）+ 转场（叠化/闪白/推拉）+ 变换/裁剪/
背景填充 + 混合模式；预览与导出共用同一渲染图。
**参考**：MetalPetal/VideoIO、gl-transitions-swift（compositor 接入模式）、zaidbren/SimpleEditor。
**出口**：能导出一个带空隙、多轨、转场和画中画的 H.264 文件，且与预览逐帧一致（Golden 对比）。

### M5 关键帧 + 常速变速 + 音频参数
2.1 关键帧、2.2 缓动、2.12 常速变速、3.1 增益、3.2 淡化、3.3 音量关键帧。
**出口**：片段能打关键帧动画、能变速、音频有淡化；全部可 undo、预览所见即所得。

### M6 调色与抠像
2.3 色彩链、2.4 LUT、2.5 示波器、2.8 色键、2.9 遮罩。
**出口**：绿幕合成 + 基础调色在预览和导出中一致。

### M7 嵌套（代理已取消）
1.9 嵌套（plan 递归）。
**出口**：嵌套序列可播放；代理不再纳入范围。

### M8 L3 语义层：字幕与智能素材
4.2 转写（mlx-whisper）、4.1 文字工具、4.3 动态字幕、4.4 形状、4.5 SVG。
同时落地工具层的 L3 查询工具（"找到他说到 XX 的片段"）。
**前置决策**：L3 IPC 选型（HTTP vs Unix socket）——宪法未决事项，需人类拍板。
**出口**：导入 → 自动转写 → 一键上字幕全链路。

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
