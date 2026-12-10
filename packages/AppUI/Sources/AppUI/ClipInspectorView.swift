import SwiftUI
import TimelineCore

enum InspectorTab: String, CaseIterable, Identifiable {
    case basic
    case color
    case key
    case motion
    case audio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .basic:
            "基本"
        case .color:
            "调色"
        case .key:
            "抠像"
        case .motion:
            "动画"
        case .audio:
            "音频"
        }
    }
}

/// Right-hand inspector. It is the human surface for the same fields the
/// `set_clip_*` agent tools mutate; both go through L1 setters and undo.
struct ClipInspectorView: View {
    @ObservedObject var model: TimelineDemoModel
    @State private var tab: InspectorTab = .basic

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(EditorPalette.stroke)
            if let clip = model.selectedClip {
                picker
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
        .background(EditorPalette.panel)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("检查器")
                .font(.system(size: 12, weight: .semibold))
            if let clip = model.selectedClip {
                Text("\(trackLabel) · \(timeRange(clip))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(EditorPalette.secondaryText)
            } else {
                Text("未选中片段")
                    .font(.system(size: 10))
                    .foregroundStyle(EditorPalette.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var picker: some View {
        Picker("检查器分区", selection: $tab) {
            ForEach(InspectorTab.allCases) { tab in
                Text(tab.title).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func tabContent(_ clip: Clip) -> some View {
        switch tab {
        case .basic:
            BasicClipTab(model: model, clip: clip)
        case .color:
            ColorClipTab(model: model, clip: clip)
        case .key:
            KeyClipTab(model: model, clip: clip)
        case .motion:
            MotionClipTab(model: model, clip: clip)
        case .audio:
            AudioClipTab(model: model, clip: clip)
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
