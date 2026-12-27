import SwiftUI
import TimelineCore

// Audio-focused page, modeled on the Fairlight layout: track list on the left,
// viewer in the middle, mixer on the right, timeline across the bottom.
// swiftlint:disable:next type_body_length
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
            Rectangle()
                .fill(EditorPalette.stroke)
                .frame(height: 1)
            TimelinePane(model: model)
                .frame(minHeight: 260)
        }
        .background(InstrumentColor.desk.color)
    }

    // MARK: - Channel list

    private var trackList: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelHeader(eyebrow: "TRACKS", title: "音轨") {
                Button {
                    model.addTrack(.audio)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .help("添加音频轨")
                .accessibilityLabel("添加音频轨")
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(model.tracks, id: \.id) { track in
                        trackRow(track)
                    }
                }
                .padding(8)
            }
        }
        .background(InstrumentSurfaceBackground(kind: .panel))
    }

    // swiftlint:disable:next function_body_length
    private func trackRow(_ track: Track) -> some View {
        let isSelected = model.selectedTrackID == track.id
        return HStack(spacing: 8) {
            channelIcon(track, isSelected: isSelected)
            VStack(alignment: .leading, spacing: 1) {
                Text(TrackLabeling.label(for: track, in: model.tracks))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text("\(track.clips.count) 个片段")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                    Text("·")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                    Text(track.isMuted ? "已静音" : "有声")
                        .font(InstrumentTypography.mono(9, weight: .semibold))
                        .foregroundStyle(
                            track.isMuted
                                ? InstrumentColor.danger.color
                                : InstrumentColor.linen.color
                        )
                }
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            InstrumentLamp(
                color: InstrumentColor.danger,
                isOn: track.isMuted,
                size: 5
            )
            Button {
                model.toggleTrackMuted(track.id)
            } label: {
                Image(systemName: track.isMuted ? "speaker.slash.fill" : "speaker.wave.2")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help(track.isMuted ? "取消静音轨道" : "静音轨道")
            .accessibilityLabel(track.isMuted ? "取消静音轨道" : "静音轨道")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(rowBackground(isSelected: isSelected))
        .contentShape(
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusControl,
                style: .continuous
            )
        )
        .onTapGesture {
            model.selectTrack(track.id)
        }
    }

    private func channelIcon(_ track: Track, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return ZStack {
            shape.fill(InstrumentColor.recess.color)
            Image(systemName: track.kind == .video ? "film" : "waveform")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(trackIconColor(track, isSelected: isSelected))
        }
        .frame(width: 24, height: 24)
        .overlay {
            shape.strokeBorder(
                isSelected
                    ? InstrumentColor.mercury.color(opacity: 0.45)
                    : InstrumentColor.edgeLight.color(opacity: 0.28),
                lineWidth: 1
            )
        }
    }

    private func trackIconColor(_ track: Track, isSelected: Bool) -> Color {
        if isSelected {
            return InstrumentColor.mercury.color
        }
        return track.kind == .video
            ? InstrumentColor.smoke.color
            : InstrumentColor.linen.color
    }

    private func rowBackground(isSelected: Bool) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        return ZStack {
            shape.fill(
                isSelected
                    ? InstrumentColor.hideRaised.color
                    : InstrumentColor.hideDeep.color.opacity(0.78)
            )
            shape.strokeBorder(
                isSelected
                    ? InstrumentColor.mercury.color(opacity: 0.5)
                    : InstrumentColor.edgeLight.color(opacity: 0.22),
                lineWidth: 1
            )
        }
    }

    // MARK: - Mixer

    private var mixer: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelHeader(eyebrow: "MIXER", title: "混音") {
                if let track = model.selectedTrack {
                    HStack(spacing: 4) {
                        InstrumentLamp(
                            color: InstrumentColor.danger,
                            isOn: track.isMuted,
                            size: 5
                        )
                        Button {
                            model.toggleTrackMuted(track.id)
                        } label: {
                            Image(systemName: track.isMuted ? "speaker.slash.fill" : "speaker.wave.2")
                                .font(.system(size: 11, weight: .medium))
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(InstrumentQuietButtonStyle())
                        .help(track.isMuted ? "取消静音轨道" : "静音轨道")
                        .accessibilityLabel(track.isMuted ? "取消静音轨道" : "静音轨道")
                    }
                }
            }
            if let clip = model.selectedClip {
                ScrollView {
                    VStack(spacing: 10) {
                        if clip.sourceKind != .video {
                            InspectorHint("图片/文字片段没有音频。")
                        }
                        embeddedAudioSection(for: clip)
                        loudnessSection(for: clip)
                        AudioClipTab(model: model, clip: clip)
                    }
                    .padding(10)
                }
            } else {
                InspectorEmptyState()
            }
        }
        .background(InstrumentSurfaceBackground(kind: .panel))
    }

    private func embeddedAudioSection(for clip: Clip) -> some View {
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
            .font(InstrumentTypography.body)
            .foregroundStyle(InstrumentColor.bone.color)
            .tint(EditorPalette.accent)
            .disabled(clip.sourceKind != .video)
            InspectorHint("关闭后只静音这个片段的声音，画面不受影响。")
        }
    }

    private func loudnessSection(for clip: Clip) -> some View {
        InspectorSection("响度表") {
            Button {
                Task { await model.analyzeSelectedClipLoudness() }
            } label: {
                Label(
                    model.isMeasuringLoudness ? "正在测量…" : "测量响度（EBU R128）",
                    systemImage: "waveform.badge.magnifyingglass"
                )
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
            .disabled(model.isMeasuringLoudness || clip.sourceKind != .video)
            if clip.sourceKind == .video, model.assetURLs[clip.assetID] != nil {
                Button("衰减到 -14 LUFS") {
                    Task { await model.normalizeSelectedClipLoudness() }
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
                .disabled(model.isMeasuringLoudness)
            }
            loudnessReadout(for: clip)
            InspectorHint("K 加权、400ms 门限、4× 过采样真峰值；只测量，不改片段增益。")
        }
    }

    // swiftlint:disable:next function_body_length
    private func loudnessReadout(for clip: Clip) -> some View {
        let report = model.loudnessClipID == clip.id ? model.clipLoudness : nil
        let isMeasuring = model.isMeasuringLoudness
        let statusTitle: String
        let lampOn: Bool
        if isMeasuring {
            statusTitle = "测量中"
            lampOn = true
        } else if report != nil {
            statusTitle = "已测量"
            lampOn = true
        } else {
            statusTitle = "未测量"
            lampOn = false
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                InstrumentLamp(
                    color: InstrumentColor.phosphor,
                    isOn: lampOn,
                    size: 5
                )
                Text("EBU R128")
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(InstrumentColor.smoke.color)
                Spacer(minLength: 0)
                Text(statusTitle)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(
                        lampOn
                            ? InstrumentColor.linen.color
                            : InstrumentColor.smoke.color
                    )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            if let report {
                Rectangle()
                    .fill(InstrumentColor.edgeLight.color(opacity: 0.24))
                    .frame(height: 1)
                VStack(spacing: 5) {
                    loudnessRow("综合响度", report.integratedLoudness, "LUFS")
                    loudnessRow("真峰值", report.truePeak, "dBTP")
                    loudnessRow("采样峰值", report.samplePeak, "dBFS")
                    if let range = report.loudnessRange {
                        loudnessRow("响度范围", range, "LU")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
            }
        }
        .background(
            InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 6)
        )
    }

    private func loudnessRow(_ title: String, _ value: Double, _ unit: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
            Spacer(minLength: 0)
            Text(
                value.isFinite
                    ? String(format: "%.1f %@", value, unit)
                    : "—"
            )
            .font(InstrumentTypography.readout)
            .foregroundStyle(InstrumentColor.bone.color)
        }
    }

    private func panelHeader<Accessory: View>(
        eyebrow: String,
        title: String,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(title)
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text(eyebrow)
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            Spacer(minLength: 0)
            accessory()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(InstrumentColor.hideDeep.color)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(EditorPalette.stroke)
                .frame(height: 1)
        }
    }
}
