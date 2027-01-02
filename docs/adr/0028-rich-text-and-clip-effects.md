# ADR 0028: 富文本样式与线性特效链进入时间线

- 状态：Accepted（2027-01-02）
- 相关：TimelineCore、EditTools、RenderPipeline、AppUI、`docs/spec/timeline-core.md`、`docs/spec/agent-tools.yaml`

## 背景

`RichTextRenderer` 与 9 个 `MetalEffectRenderer` 内核此前只存在于 RenderPipeline 库层，时间线模型、渲染合成、工具层与检查器都没有对应字段，用户无法把效果真正落到片段上。需要把两者接入同一套确定性时间线/撤销/持久化路径，同时保证旧工程可读。

## 决定

1. `ClipText` 追加可选/带默认值的富文本字段：`gradientEndColor`、`verticalAlignment`、`backgroundCornerRadius`、`backgroundPadding`、`shadowColor/Opacity/Blur/OffsetX/OffsetY`、`lineSpacing`、`kerning`。全部通过 setter/解码校验；旧 JSON 用 `decodeIfPresent` 默认值解码，属于 additive 变更。
2. `Clip` 追加 `effects: [ClipEffect]`（默认 `[]`，最多 16 个）。每个效果带 `kind`（blur/sharpen/glow/vignette/grain/pixelate/halftone/edge/chromaticAberration）、有界 `amount` 与可选 `radius`、`enabled`。`MetalEffectRenderer` 按数组顺序应用。
3. 渲染链（CompositionPlan/CompositionSegment/嵌套窗口化/转场/导出）携带 effects，Metal 合成器调用效果渲染器；检查器新增「特效」页支持添加/排序/移除/参数滑杆，文字检查器接入全部新字段。
4. 工具层：`set_clip_effects` 支持替换/追加/清空并在 `docs/spec/agent-tools.yaml` 升到 schema v8；`insert_text_clip`/`set_clip_text` 接受富文本字段并同步 `ToolCatalog+JSON`。schema 为 additive，纯工具 29→30。
5. 能力中心新增时间线字幕、精确去词、降噪并插入新音轨、音频同步与说话人分析入口，对应 5 个 App-local 工具（3 个可写，走同一 `expected_timeline_version`/undo/持久化路径）。

## 后果与限制

- 历史工程无需迁移；不写 effects/新样式时输出与旧版本一致。旧 `set_clip_text` 仍为整对象替换，省略字段回退默认值（既有行为，调用方应传全量样式）。
- `maxWidthFraction`/`maxHeightFraction` 暂不持久化；任意 DAG 后置、效果预设库未做。
- 未新增第三方依赖；效果内核仍是库层 API。Rust/Swift 测试、SwiftLint 与 Python sidecar 检查结果记录在 `CHANGELOG.md`。
