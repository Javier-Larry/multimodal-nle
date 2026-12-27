import SwiftUI
import TimelineCore

struct BasicClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var transitionKind: TransitionKind = .crossDissolve
    @State private var transitionDuration: Double = 0.5
    @State private var speedCurve = [0.8, 1.0, 1.2, 0.9, 1.4]
    @State private var freezeSeconds = 2.0

    var body: some View {
        VStack(spacing: 10) {
            transformSection
            composeSection
            speedSection
            transitionSection
            if clip.sourceKind == .image {
                photoSection
            }
        }
        .onAppear(perform: syncTransition)
        .onChange(of: clip.id) { _, _ in syncTransition() }
    }

    private var transformSection: some View {
        InspectorSection("变换") {
            InspectorSlider(
                "位置 X",
                range: -1...1,
                value: clip.transform.positionX,
                format: percent
            ) { value in
                var transform = clip.transform
                transform.positionX = value
                model.setSelectedClipTransform(transform)
            }
            InspectorSlider(
                "位置 Y",
                range: -1...1,
                value: clip.transform.positionY,
                format: percent
            ) { value in
                var transform = clip.transform
                transform.positionY = value
                model.setSelectedClipTransform(transform)
            }
            InspectorSlider("缩放", range: 0.1...3, value: clip.transform.scale) { value in
                var transform = clip.transform
                transform.scale = value
                model.setSelectedClipTransform(transform)
            }
            InspectorSlider(
                "旋转",
                range: -180...180,
                value: clip.transform.rotationDegrees
            ) { value in
                var transform = clip.transform
                transform.rotationDegrees = value
                model.setSelectedClipTransform(transform)
            }
            InspectorSlider(
                "不透明度",
                range: 0...1,
                value: clip.transform.opacity,
                format: percent
            ) { value in
                var transform = clip.transform
                transform.opacity = value
                model.setSelectedClipTransform(transform)
            }
        }
    }

    private var photoSection: some View {
        InspectorSection("照片显示") {
            HStack(spacing: 6) {
                InspectorChip(
                    title: "填充",
                    isActive: clip.transform.scale > 1.01
                ) {
                    model.setSelectedClipPhotoFill(true)
                }
                InspectorChip(
                    title: "完整",
                    isActive: clip.transform.scale <= 1.01
                ) {
                    model.setSelectedClipPhotoFill(false)
                }
                Spacer()
            }
            InspectorHint("填充会按 16:9 裁切竖图，完整会保留黑边。")
        }
    }

    private var composeSection: some View {
        InspectorSection("合成") {
            Picker(
                "混合模式",
                selection: Binding(
                    get: { clip.blendMode },
                    set: { model.setSelectedClipBlendMode($0) }
                )
            ) {
                ForEach(ClipBlendMode.allCases, id: \.self) { mode in
                    Text(mode.editorTitle).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .font(InstrumentTypography.caption)
        }
    }

    private var speedSection: some View {
        InspectorSection("速度") {
            HStack(spacing: 6) {
                ForEach(SpeedPreset.all, id: \.label) { preset in
                    InspectorChip(
                        title: preset.label,
                        isActive: clip.speed == preset.speed
                    ) {
                        model.setSelectedClipSpeed(preset.speed)
                    }

                }
                Spacer()
            }
            if clip.sourceKind == .video {
                HStack(spacing: 6) {
                    Button("慢→快") {
                        model.applySpeedRamp(
                            startMultiplier: 0.6,
                            endMultiplier: 1.6
                        )
                    }
                    Button("快→慢") {
                        model.applySpeedRamp(
                            startMultiplier: 1.6,
                            endMultiplier: 0.6
                        )
                    }
                    Button("冻结帧") {
                        Task {
                            await model.freezeFrameAtPlayhead(
                                durationSeconds: freezeSeconds
                            )
                        }
                    }
                    Button("倒放") {
                        Task { await model.reverseSelectedClip() }
                    }
                    .disabled(model.isTimeEffectProcessing)
                    Spacer()
                }
                .controlSize(.small)
                HStack(spacing: 4) {
                    Text("冻结时长")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.linen.color)
                        .lineLimit(1)
                    Picker("", selection: $freezeSeconds) {
                        ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { value in
                            Text("\(Int(value))s").tag(value)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .tint(InstrumentColor.mercury.color)
                }
                DisclosureGroup("自定义速度曲线") {
                    SpeedCurveEditor(values: $speedCurve)
                    HStack {
                        Button("应用曲线") {
                            model.applySpeedCurve(speedCurve)
                        }
                        .controlSize(.small)
                        Button("重置") {
                            speedCurve = [1, 1, 1, 1, 1]
                        }
                        .controlSize(.small)
                        Spacer()
                    }
                    InspectorHint("拖动 5 个点改变速度；应用后仍是普通片段。")
                }
                .font(InstrumentTypography.caption)
                InspectorHint("速度渐变会拆成 8 段普通片段，总时长不变。")
            } else {
                InspectorHint("变速会重算片段时长，并把关键帧按媒体时间重映射。")
            }
        }
    }

    private var transitionSection: some View {
        InspectorSection("出点转场") {
            if model.canApplyTransition {
                Picker("类型", selection: $transitionKind) {
                    ForEach([TransitionKind.crossDissolve, .wipe, .slide], id: \.self) {
                        Text($0.editorTitle).tag($0)
                    }
                }
                .pickerStyle(.menu)
                .font(InstrumentTypography.caption)
                InspectorSlider(
                    "时长",
                    range: 0.1...max(0.15, transitionLimit),
                    value: transitionDuration,
                    format: { String(format: "%.2fs", $0) },
                    onCommit: { transitionDuration = $0 }
                )
                HStack {
                    Button("应用") {
                        applyTransition()
                    }
                    .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
                    Button("清除") {
                        model.setSelectedClipTransition(nil)
                    }
                    .controlSize(.small)
                    .disabled(clip.transitionOut == nil)
                }
                InspectorHint("转场需要下个片段紧邻；渲染时会按可用 handle 自动缩短。")
            } else {
                InspectorHint("下个片段不紧邻这个出点，无法设置转场。")
            }
        }
    }

    private var transitionLimit: Double {
        guard let next = model.nextClipAfterSelected else { return 0.5 }
        let current = seconds(clip.destRange.duration)
        let following = seconds(next.destRange.duration)
        return min(current, following, 2)
    }

    private func applyTransition() {
        let duration = time(seconds: transitionDuration)
        do {
            let transition = try Transition(kind: transitionKind, duration: duration)
            model.setSelectedClipTransition(transition)
        } catch {
            model.fail("转场时长无效。")
        }
    }

    private func syncTransition() {
        transitionKind = clip.transitionOut?.kind ?? .crossDissolve
        transitionDuration = min(
            clip.transitionOut.map { seconds($0.duration) } ?? 0.5,
            max(0.15, transitionLimit)
        )
    }

    private func time(seconds: Double) -> RationalTime {
        (try? RationalTime(num: Int64((seconds * 600).rounded()), den: 600)) ?? .zero
    }

    private func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }

    private func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value * 100)
    }
}

private struct SpeedPreset {
    let label: String
    let speed: ClipSpeed

    static let all: [SpeedPreset] = [
        SpeedPreset(label: "0.5×", speed: (try? ClipSpeed(num: 1, den: 2)) ?? .normal),
        SpeedPreset(label: "1×", speed: .normal),
        SpeedPreset(label: "1.5×", speed: (try? ClipSpeed(num: 3, den: 2)) ?? .normal),
        SpeedPreset(label: "2×", speed: (try? ClipSpeed(num: 2, den: 1)) ?? .normal)
    ]
}
