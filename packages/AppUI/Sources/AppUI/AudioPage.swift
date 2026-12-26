import SwiftUI
import TimelineCore

/// Audio-focused page, modeled on the Fairlight layout: track list on the left,
/// viewer in the middle, mixer on the right, timeline across the bottom.
struct AudioPage: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                trackList
                    .frame(minWidth: 220, idealWidth: 250, maxWidth: 300)
                VStack(spacing: 0) {
                    PreviewPane(model: model, showsTransformOverlay: false)
                    Spacer(minLength: 0)
                }
                .frame(minWidth: 480)
                mixer
                    .frame(minWidth: 310, idealWidth: 340, maxWidth: 400)
            }
            .frame(minHeight: 250, idealHeight: 320)
            Divider().overlay(EditorPalette.stroke)
            TimelinePane(model: model)
                .frame(minHeight: 260)
        }
        .background(EditorPalette.background)
    }

    private var trackList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("音轨")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    model.addTrack(.audio)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("添加音频轨")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(model.tracks, id: \.id) { track in
                        trackRow(track)
                    }
                }
                .padding(8)
            }
        }
        .background(EditorPalette.panel)
    }

    private func trackRow(_ track: Track) -> some View {
        HStack(spacing: 8) {
            Image(systemName: track.kind == .video ? "film" : "waveform")
                .foregroundStyle(
                    track.kind == .video
                        ? EditorPalette.accent
                        : Color.green.opacity(0.8)
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(TrackLabeling.label(for: track, in: model.tracks))
                    .font(.system(size: 11, weight: .medium))
                Text("\(track.clips.count) 个片段")
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.tertiaryText)
            }
            Spacer()
            Button {
                model.toggleTrackMuted(track.id)
            } label: {
                Image(systemName: track.isMuted ? "speaker.slash.fill" : "speaker.wave.2")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(track.isMuted ? .red : EditorPalette.secondaryText)
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    model.selectedTrackID == track.id
                        ? EditorPalette.accentSoft
                        : Color.white.opacity(0.035)
                )
        )
        .onTapGesture {
            model.selectTrack(track.id)
        }
    }

    private var mixer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("混音")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if let track = model.selectedTrack {
                    Button {
                        model.toggleTrackMuted(track.id)
                    } label: {
                        Image(systemName: track.isMuted ? "speaker.slash.fill" : "speaker.wave.2")
                    }
                    .buttonStyle(.borderless)
                    .help(track.isMuted ? "取消静音轨道" : "静音轨道")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            Divider().overlay(EditorPalette.stroke)
            if let clip = model.selectedClip {
                ScrollView {
                    VStack(spacing: 10) {
                        if clip.sourceKind != .video {
                            InspectorHint("图片/文字片段没有音频。")
                        }
                        InspectorSection("原声") {
                            Toggle(
                                "保留视频原声",
                                isOn: Binding(
                                    get: { clip.audioMode == .embedded },
                                    set: {
                                        model.setSelectedClipAudioMode(
                                            $0 ? .embedded : .muted
                                        )
                                    }
                                )
                            )
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .disabled(clip.sourceKind != .video)
                            InspectorHint("关闭后只静音这个片段的声音，画面不受影响。")
                        }
                        loudnessSection(for: clip)
                        AudioClipTab(model: model, clip: clip)
                    }
                    .padding(10)
                }
            } else {
                InspectorEmptyState()
            }
        }
        .background(EditorPalette.panel)
    }

    @ViewBuilder
    private func loudnessSection(for clip: Clip) -> some View {
        InspectorSection("响度表") {
            Button {
                Task { await model.analyzeSelectedClipLoudness() }
            } label: {
                Label(
                    model.isMeasuringLoudness ? "正在测量…" : "测量响度（EBU R128）",
                    systemImage: "waveform.badge.magnifyingglass"
                )
                .font(.system(size: 10))
            }
            .controlSize(.small)
            .disabled(model.isMeasuringLoudness || clip.sourceKind != .video)
            if clip.sourceKind == .video, model.assetURLs[clip.assetID] != nil {
                Button("衰减到 -14 LUFS") {
                    Task { await model.normalizeSelectedClipLoudness() }
                }
                .controlSize(.small)
                .disabled(model.isMeasuringLoudness)
            }
            if let report = model.clipLoudness, model.loudnessClipID == clip.id {
                VStack(alignment: .leading, spacing: 3) {
                    loudnessRow("综合响度", report.integratedLoudness, "LUFS")
                    loudnessRow("真峰值", report.truePeak, "dBTP")
                    loudnessRow("采样峰值", report.samplePeak, "dBFS")
                    if let range = report.loudnessRange {
                        loudnessRow("响度范围", range, "LU")
                    }
                }
            }
            InspectorHint("K 加权、400ms 门限、4× 过采样真峰值；只测量，不改片段增益。")
        }
    }

    private func loudnessRow(_ title: String, _ value: Double, _ unit: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(EditorPalette.secondaryText)
            Spacer()
            Text(
                value.isFinite
                    ? String(format: "%.1f %@", value, unit)
                    : "—"
            )
            .font(.system(size: 10, design: .monospaced))
        }
    }
}
