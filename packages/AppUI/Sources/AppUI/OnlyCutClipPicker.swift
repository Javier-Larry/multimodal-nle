import EditTools
import SwiftUI
import TimelineCore

/// One timeline clip offered by the Only Cut picker. Names and times come from
/// the live project; nothing here is synthesised for display.
struct OnlyCutClipChoice: Identifiable, Hashable {
    let id: ClipID
    let title: String
    let trackLabel: String
    let kindLabel: String
    let symbol: String
    let startSeconds: Double
    let endSeconds: Double
    let trackIndex: Int
    let clipIndex: Int
}

private struct OnlyCutClipDescription {
    let title: String
    let kindLabel: String
    let symbol: String
}

extension TimelineDemoModel {
    /// Every clip on the current sequence, in track then timeline order.
    var onlyCutClipChoices: [OnlyCutClipChoice] {
        guard let sequence = currentSequence else { return [] }
        var choices: [OnlyCutClipChoice] = []
        for (trackIndex, track) in sequence.tracks.enumerated() {
            let trackLabel = TrackLabeling.label(for: track, in: sequence.tracks)
            for (clipIndex, clip) in track.clips.enumerated() {
                let described = describeOnlyCutClip(
                    clip,
                    trackKind: track.kind,
                    index: clipIndex
                )
                choices.append(
                    OnlyCutClipChoice(
                        id: clip.id,
                        title: described.title,
                        trackLabel: trackLabel,
                        kindLabel: described.kindLabel,
                        symbol: described.symbol,
                        startSeconds: EditTime.seconds(clip.destRange.start),
                        endSeconds: EditTime.seconds(clip.destRange.end),
                        trackIndex: trackIndex,
                        clipIndex: clipIndex
                    )
                )
            }
        }
        return choices.sorted {
            $0.trackIndex != $1.trackIndex
                ? $0.trackIndex < $1.trackIndex
                : $0.clipIndex < $1.clipIndex
        }
    }

    func onlyCutChoice(for clipID: ClipID?) -> OnlyCutClipChoice? {
        guard let clipID else { return nil }
        return onlyCutClipChoices.first { $0.id == clipID }
    }

    private func describeOnlyCutClip(
        _ clip: Clip,
        trackKind: TrackKind,
        index: Int
    ) -> OnlyCutClipDescription {
        switch clip.sourceKind {
        case .text:
            let content = clip.text?.content
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return OnlyCutClipDescription(
                title: content.isEmpty ? "文字" : content,
                kindLabel: "文字",
                symbol: "textformat"
            )
        case .image:
            let name = assetURLs[clip.assetID]?.lastPathComponent ?? "图片 \(index + 1)"
            return OnlyCutClipDescription(
                title: name,
                kindLabel: "图片",
                symbol: "photo"
            )
        case .sequence:
            return OnlyCutClipDescription(
                title: "嵌套序列",
                kindLabel: "序列",
                symbol: "square.stack.3d.up"
            )
        case .video:
            let audio = trackKind == .audio || isAudioClip(clip)
            let kindLabel = audio ? "音频" : "视频"
            let title = assetURLs[clip.assetID]?.lastPathComponent
                ?? "\(kindLabel) \(index + 1)"
            return OnlyCutClipDescription(
                title: title,
                kindLabel: kindLabel,
                symbol: audio ? "waveform" : "film"
            )
        }
    }

    private func isAudioClip(_ clip: Clip) -> Bool {
        guard let url = assetURLs[clip.assetID] else { return false }
        return Self.isAudioFile(url)
    }
}

/// Modal chooser shown when Only Cut is selected. Picking a row stores the
/// target clip id and dismisses; cancelling leaves the mode unarmed and the
/// caller falls back to the previous agent mode.
struct OnlyCutClipPicker: View {
    @ObservedObject var model: TimelineDemoModel
    @Binding var selectedClipID: ClipID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            pickerHeader
            Divider().overlay(EditorPalette.stroke)
            if model.onlyCutClipChoices.isEmpty {
                emptyState
            } else {
                clipList
            }
            Divider().overlay(EditorPalette.stroke)
            pickerFooter
        }
        .frame(width: 560, height: 540)
        .background(InstrumentSurfaceBackground(kind: .chassis, grain: true))
    }

    private var pickerHeader: some View {
        HStack(alignment: .top, spacing: 10) {
            AgentOrbMark(size: 22)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text("只剪这一段")
                    .font(InstrumentTypography.title)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("AI 只能修改你选中的片段；其它片段、轨道、标记与序列保持不变。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("取消") { dismiss() }
                .buttonStyle(InstrumentQuietButtonStyle())
        }
        .padding(16)
        .background(InstrumentColor.hideDeep.color)
    }

    private var clipList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(model.onlyCutClipChoices) { choice in
                    OnlyCutClipRow(
                        choice: choice,
                        isSelected: choice.id == selectedClipID
                    ) {
                        selectedClipID = choice.id
                        dismiss()
                    }
                }
            }
            .padding(14)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "film.stack")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(InstrumentColor.smoke.color)
            Text("时间线上还没有片段")
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text("先在剪辑页导入素材或添加片段，再回来选择要剪的那一个。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var pickerFooter: some View {
        HStack(spacing: 10) {
            if let choice = model.onlyCutChoice(for: selectedClipID) {
                Text("当前：\(choice.title) · \(choice.trackLabel)")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(1)
            } else {
                Text("未选择时不会启用 Only Cut。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            Spacer(minLength: 8)
            Text("\(model.onlyCutClipChoices.count) 个片段")
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
            Button("取消") { dismiss() }
                .buttonStyle(InstrumentSecondaryButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(InstrumentColor.hideDeep.color)
    }
}

private struct OnlyCutClipRow: View {
    let choice: OnlyCutClipChoice
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: choice.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(
                        isSelected
                            ? InstrumentColor.actionInk.color
                            : InstrumentColor.linen.color
                    )
                    .frame(width: 28, height: 28)
                    .background {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                isSelected
                                    ? InstrumentColor.action.color
                                    : InstrumentColor.hideRaised.color
                            )
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.title)
                        .font(InstrumentTypography.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(InstrumentColor.bone.color)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(choice.trackLabel) · \(choice.kindLabel)")
                        .font(InstrumentTypography.readoutSmall)
                        .foregroundStyle(InstrumentColor.smoke.color)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(
                    String(
                        format: "%.1fs – %.1fs",
                        choice.startSeconds,
                        choice.endSeconds
                    )
                )
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.linen.color)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(
                        isSelected
                            ? InstrumentColor.signal.color
                            : InstrumentColor.smoke.color
                    )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusCard,
                    style: .continuous
                )
                .fill(
                    isHovered
                        ? InstrumentColor.hideRaised.color
                        : InstrumentColor.hideBase.color
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusCard,
                        style: .continuous
                    )
                    .strokeBorder(
                        isSelected
                            ? InstrumentColor.focus.color(opacity: 0.6)
                            : InstrumentColor.edgeLight.color(opacity: 0.28),
                        lineWidth: 1
                    )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
