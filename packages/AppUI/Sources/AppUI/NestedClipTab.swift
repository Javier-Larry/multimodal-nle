import SwiftUI
import TimelineCore

/// Inspector for a placed sequence. The clip is a window onto the child, so
/// effects live inside the child; this tab only exposes placement and sound.
struct NestedClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    private var child: Sequence? {
        guard let id = clip.nestedSequenceID else { return nil }
        return model.project.sequences.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 10) {
            InspectorSection("嵌套序列") {
                if let child {
                    Text(child.name)
                        .font(InstrumentTypography.section)
                        .foregroundStyle(InstrumentColor.bone.color)
                        .lineLimit(1)
                    Text("\(child.tracks.reduce(0) { $0 + $1.clips.count }) 片段 · \(model.secondsText(child.duration))")
                        .font(InstrumentTypography.readoutSmall)
                        .foregroundStyle(InstrumentColor.linen.color)
                        .lineLimit(1)
                    Button {
                        model.openNestedClip(clip.id)
                    } label: {
                        Label("进入序列编辑", systemImage: "arrow.forward.square")
                    }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
                } else {
                    Text("子序列已不存在。")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.danger.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            InspectorSection("放置窗口") {
                Text(
                    "\(model.secondsText(clip.sourceRange.start)) – "
                        + model.secondsText(clip.sourceRange.end)
                )
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
                Text("在时间轴上 \(model.secondsText(clip.destRange.start)) – \(model.secondsText(clip.destRange.end))")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .lineLimit(1)
                InspectorHint("拖片段左右边缘可以改窗口；窗口不会改动子序列本身。")
            }

            InspectorSection("声音") {
                Toggle(
                    "静音子序列声音",
                    isOn: Binding(
                        get: { clip.audioMode == .muted },
                        set: { model.setSelectedClipAudioMode($0 ? .muted : .embedded) }
                    )
                )
                .toggleStyle(.checkbox)
                .font(InstrumentTypography.caption)
                .tint(InstrumentColor.mercury.color)
            }

            InspectorHint("v1 的嵌套片段不支持直接变换、调色、遮罩或转场；这些请在子序列内设置。")
        }
    }
}
