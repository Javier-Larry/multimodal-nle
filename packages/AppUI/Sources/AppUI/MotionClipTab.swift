import SwiftUI
import TimelineCore

struct MotionClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    var body: some View {
        VStack(spacing: 10) {
            InspectorSection("当前关键帧") {
                if let animation = clip.animation {
                    ForEach(animation.tracks, id: \.property) { track in
                        HStack {
                            Text(track.property.editorTitle)
                                .font(.system(size: 11))
                            Spacer()
                            Text("\(track.keyframes.count) 帧")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(EditorPalette.secondaryText)
                        }
                    }
                    Button("清除全部关键帧") {
                        model.setSelectedClipAnimation(nil)
                    }
                    .controlSize(.small)
                } else {
                    InspectorHint("这个片段还没有关键帧，用下面的预设快速开始。")
                }
            }
            InspectorSection("预设") {
                HStack(spacing: 6) {
                    Button("淡入") { applyFadeIn() }
                    Button("淡出") { applyFadeOut() }
                    Button("淡入淡出") { applyFadeInOut() }
                    Spacer()
                }
                .controlSize(.small)
                InspectorHint("关键帧时间以片段本地 destination 时间计，变速会按媒体时间重映射。")
            }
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
}
