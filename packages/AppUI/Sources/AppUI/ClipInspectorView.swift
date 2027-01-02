import SwiftUI
import TimelineCore

public enum InspectorTab: String, CaseIterable, Identifiable, Sendable {
    case basic
    case color
    case key
    case mask
    case motion
    case effects
    case audio
    case text

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .basic:
            "基本"
        case .color:
            "调色"
        case .key:
            "抠像"
        case .mask:
            "遮罩"
        case .motion:
            "动画"
        case .effects:
            "特效"
        case .audio:
            "音频"
        case .text:
            "文字"
        }
    }

    public var icon: String {
        switch self {
        case .basic:
            "slider.horizontal.3"
        case .color:
            "circle.grid.cross"
        case .key:
            "person.crop.rectangle"
        case .mask:
            "hexagon"
        case .motion:
            "point.3.connected.trianglepath.dotted"
        case .effects:
            "sparkles"
        case .audio:
            "waveform"
        case .text:
            "textformat"
        }
    }
}

/// Right-hand inspector. It is the human surface for the same fields the
/// `set_clip_*` agent tools mutate; both go through L1 setters and undo.
struct ClipInspectorView: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(InstrumentColor.edgeLight.color(opacity: 0.3))
                .frame(height: 1)
            if let clip = model.selectedClip {
                if clip.sourceKind != .sequence {
                    picker
                }
                ScrollView {
                    VStack(spacing: 10) {
                        tabContent(clip)
                    }
                    .padding(10)
                }
            } else {
                InspectorEmptyState()
            }
        }
        .instrumentSurface(.chassis)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("检查器")
                .font(InstrumentTypography.title)
                .foregroundStyle(InstrumentColor.bone.color)
            if let clip = model.selectedClip {
                Text("\(trackLabel) · \(timeRange(clip))")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .lineLimit(1)
            } else {
                Text("未选中片段")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var picker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(InspectorTab.allCases) { tab in
                    EditorToolTile(
                        icon: tab.icon,
                        title: tab.title,
                        isActive: model.inspectorTab == tab
                    ) {
                        model.inspectorTab = tab
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func tabContent(_ clip: Clip) -> some View {
        if clip.sourceKind == .sequence {
            NestedClipTab(model: model, clip: clip)
        } else {
            switch model.inspectorTab {
            case .basic:
                BasicClipTab(model: model, clip: clip)
            case .color:
                ColorClipTab(model: model, clip: clip)
            case .key:
                KeyClipTab(model: model, clip: clip)
            case .mask:
                MaskClipTab(model: model, clip: clip)
            case .motion:
                MotionClipTab(model: model, clip: clip)
            case .effects:
                EffectsClipTab(model: model, clip: clip)
            case .audio:
                AudioClipTab(model: model, clip: clip)
            case .text:
                TextClipTab(model: model, clip: clip)
            }
        }
    }

    private var trackLabel: String {
        guard let clipID = model.selectedClipID else { return "片段" }
        guard
            let track = model.tracks.first(where: { $0.clips.contains { $0.id == clipID } })
        else {
            return "片段"
        }
        return TrackLabeling.label(for: track, in: model.tracks)
    }

    private func timeRange(_ clip: Clip) -> String {
        "\(seconds(clip.destRange.start))–\(seconds(clip.destRange.end))"
    }

    private func seconds(_ time: RationalTime) -> String {
        String(format: "%.2fs", Double(time.num) / Double(time.den))
    }
}
