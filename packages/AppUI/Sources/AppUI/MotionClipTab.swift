// swiftlint:disable type_body_length
import RenderPipeline
import SwiftUI
import TimelineCore

struct MotionClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var property: ClipTransformProperty = .opacity
    @State private var selectedIndex: Int?
    @State private var targetMode = 0
    @State private var targetX = 0.5
    @State private var targetY = 0.5
    @State private var targetWidth = 0.2
    @State private var targetHeight = 0.2

    var body: some View {
        VStack(spacing: 10) {
            manualSection
            presets
            stabilization
            if clip.sourceKind == .text {
                textTracking
            }
        }
        .onChange(of: clip.id) { _, _ in
            selectedIndex = nil
        }
        .onChange(of: property) { _, _ in
            selectedIndex = nil
        }
    }

    private var manualSection: some View {
        InspectorSection("手动关键帧") {
            Picker("属性", selection: $property) {
                ForEach(ClipTransformProperty.allCases, id: \.self) { property in
                    Text(property.editorTitle).tag(property)
                }
            }
            .pickerStyle(.menu)
            .font(InstrumentTypography.caption)

            if let track = model.animationTrack(for: property) {
                KeyframeCurveEditor(
                    track: track,
                    duration: model.selectedClipDurationSeconds,
                    valueRange: model.valueRange(for: property),
                    playhead: Double(model.selectedClipLocalTime.num)
                        / Double(model.selectedClipLocalTime.den),
                    selectedIndex: $selectedIndex
                ) { index, time, value in
                    model.updateKeyframe(
                        for: property,
                        index: index,
                        time: time,
                        value: value,
                        easing: track.keyframes[index].easing
                    )
                }
                keyframeList(track)
            } else {
                InspectorHint("这个属性还没有关键帧。把播放头移到想开始的位置，点下面的按钮。")
            }

            HStack(spacing: 6) {
                Button {
                    model.addKeyframe(for: property)
                } label: {
                    Label("在播放头打关键帧", systemImage: "diamond.fill")
                }
                .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
                Button {
                    guard let selectedIndex else { return }
                    model.removeKeyframe(for: property, at: selectedIndex)
                    self.selectedIndex = nil
                } label: {
                    Image(systemName: "trash")
                }
                .controlSize(.small)
                .disabled(selectedIndex == nil)
            }
            if let track = model.animationTrack(for: property),
               let selectedIndex,
               track.keyframes.indices.contains(selectedIndex) {
                EasingPicker(
                    easing: track.keyframes[selectedIndex].easing
                ) { easing in
                    model.setKeyframeEasing(
                        for: property,
                        index: selectedIndex,
                        easing: easing
                    )
                }
            }
        }
    }

    private func keyframeList(_ track: TransformTrack) -> some View {
        VStack(spacing: 3) {
            ForEach(track.keyframes.indices, id: \.self) { index in
                let keyframe = track.keyframes[index]
                Button {
                    selectedIndex = index
                } label: {
                    HStack {
                        Image(systemName: "diamond.fill")
                            .font(.system(size: 8))
                        Text(String(format: "%.2fs", seconds(keyframe.time)))
                            .lineLimit(1)
                        Spacer()
                        Text(String(format: "%.2f", keyframe.value))
                            .lineLimit(1)
                    }
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(
                        selectedIndex == index
                            ? InstrumentColor.mercury.color
                            : InstrumentColor.linen.color
                    )
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(
                                selectedIndex == index
                                    ? InstrumentColor.mercury.color(opacity: 0.16)
                                    : InstrumentColor.recess.color
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(
                                selectedIndex == index
                                    ? InstrumentColor.mercury.color(opacity: 0.45)
                                    : InstrumentColor.edgeLight.color(opacity: 0.22),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var stabilization: some View {
        InspectorSection("画面防抖") {
            Button {
                Task { await model.stabilizeSelectedClip() }
            } label: {
                Label(
                    model.isAnalyzing ? "正在分析…" : "分析并生成防抖关键帧",
                    systemImage: "wand.and.stars"
                )
                .font(InstrumentTypography.caption)
            }
            .controlSize(.small)
            .disabled(
                model.isAnalyzing || model.assetURLs[clip.assetID] == nil
            )
            InspectorHint("逐帧平移配准后生成位置关键帧；不改源文件，可 undo。")
        }
    }

    private var textTracking: some View {
        InspectorSection("文字追踪") {
            Picker("目标", selection: $targetMode) {
                Text("最大人脸").tag(0)
                Text("画面中心点").tag(1)
                Text("自定义矩形").tag(2)
            }
            .pickerStyle(.menu)
            .font(InstrumentTypography.caption)
            if targetMode == 1 {
                InspectorSlider("X", range: 0...1, value: targetX) { targetX = $0 }
                InspectorSlider("Y", range: 0...1, value: targetY) { targetY = $0 }
            }
            if targetMode == 2 {
                InspectorSlider("X", range: 0...0.9, value: targetX) { targetX = $0 }
                InspectorSlider("Y", range: 0...0.9, value: targetY) { targetY = $0 }
                InspectorSlider("宽", range: 0.05...0.8, value: targetWidth) { targetWidth = $0 }
                InspectorSlider("高", range: 0.05...0.8, value: targetHeight) { targetHeight = $0 }
            }
            Button {
                Task { await model.trackSelectedTextToVideo(target: trackingTarget) }
            } label: {
                Label(
                    model.isAnalyzing ? "正在追踪…" : "开始文字追踪",
                    systemImage: "scope"
                )
                .font(InstrumentTypography.caption)
            }
            .controlSize(.small)
            .disabled(model.isAnalyzing)
            InspectorHint("追踪人脸、中心点或自定义矩形，把移动写成文字片段的位置关键帧；不改源素材，可 undo。")
        }
    }

    private var trackingTarget: TrackingTarget {
        switch targetMode {
        case 1:
            .point(CGPoint(x: targetX, y: targetY))
        case 2:
            .rect(
                CGRect(
                    x: targetX,
                    y: targetY,
                    width: targetWidth,
                    height: targetHeight
                )
            )
        default:
            .face
        }
    }

    private var presets: some View {
        InspectorSection("预设") {
            HStack(spacing: 6) {
                Button("淡入") { applyFadeIn() }
                Button("淡出") { applyFadeOut() }
                Button("淡入淡出") { applyFadeInOut() }
                Spacer()
            }
            .controlSize(.small)
            if clip.animation != nil {
                Button("清除全部关键帧") {
                    model.setSelectedClipAnimation(nil)
                    selectedIndex = nil
                }
                .controlSize(.small)
            }
            InspectorHint("关键帧时间以片段本地 destination 时间计，变速会按媒体时间重映射。")
        }
    }

    private func applyFadeIn() {
        let fade = min(time(0.5), clip.destRange.duration)
        guard
            let track = try? TransformTrack(
                property: .opacity,
                keyframes: [
                    try TransformKeyframe(time: .zero, value: 0),
                    try TransformKeyframe(time: fade, value: 1)
                ]
            )
        else {
            return
        }
        apply([track])
    }

    private func applyFadeOut() {
        let duration = clip.destRange.duration
        let fade = min(time(0.5), duration)
        guard
            let start = try? duration - fade,
            let track = try? TransformTrack(
                property: .opacity,
                keyframes: [
                    try TransformKeyframe(time: start, value: 1),
                    try TransformKeyframe(time: duration, value: 0)
                ]
            )
        else {
            return
        }
        apply([track])
    }

    private func applyFadeInOut() {
        let duration = clip.destRange.duration
        let seconds = Double(duration.num) / Double(duration.den)
        guard seconds > 0.1 else { return }
        let fade = time(min(0.4, seconds / 3))
        guard
            let fadeOutStart = try? duration - fade,
            let track = try? TransformTrack(
                property: .opacity,
                keyframes: [
                    try TransformKeyframe(time: .zero, value: 0),
                    try TransformKeyframe(time: fade, value: 1),
                    try TransformKeyframe(time: fadeOutStart, value: 1),
                    try TransformKeyframe(time: duration, value: 0)
                ]
            )
        else {
            return
        }
        apply([track])
    }

    private func apply(_ tracks: [TransformTrack]) {
        guard let animation = try? ClipAnimation(tracks: tracks) else {
            model.fail("关键帧时间超出片段范围。")
            return
        }
        model.setSelectedClipAnimation(animation)
    }

    private func time(_ seconds: Double) -> RationalTime {
        (try? RationalTime(num: Int64((seconds * 600).rounded()), den: 600)) ?? .zero
    }

    private func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }
}

private struct EasingPicker: View {
    let easing: KeyframeEasing
    let onChange: (KeyframeEasing) -> Void

    var body: some View {
        Picker("缓动", selection: Binding(
            get: { easing },
            set: onChange
        )) {
            ForEach(KeyframeEasing.allCases, id: \.self) { easing in
                Text(easing.editorTitle).tag(easing)
            }
        }
        .pickerStyle(.menu)
        .font(InstrumentTypography.caption)
        .controlSize(.small)
    }
}

// swiftlint:enable type_body_length
