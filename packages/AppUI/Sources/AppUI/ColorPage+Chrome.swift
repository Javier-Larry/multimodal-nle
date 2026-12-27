// swiftlint:disable file_length
import RenderPipeline
import SwiftUI
import TimelineCore

extension ColorPage {
    // MARK: - Clip strip

    var clipStrip: some View {
        VStack(alignment: .leading, spacing: 0) {
            InstrumentSectionTitle(
                title: "片段",
                detail: "\(stripClips.count) 个",
                eyebrow: "CLIP STRIP"
            )
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 6)
            clipStripRuler
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(stripClips, id: \.id) { clip in
                        clipCard(clip)
                    }
                }
                .padding(8)
            }
        }
        .background(EditorPalette.panel)
    }

    func clipCard(_ clip: Clip) -> some View {
        let isSelected = clip.id == model.selectedClipID
        return clipCardContent(clip, isSelected: isSelected)
            .padding(5)
            .background { clipCardBackground(isSelected: isSelected) }
            .overlay { clipCardBorder(isSelected: isSelected) }
            .overlay(alignment: .leading) {
                clipSelectionRail(isSelected: isSelected)
            }
            .onTapGesture {
                model.selectClip(clip.id)
            }
    }

    private var stripClips: [Clip] {
        model.videoTracks.flatMap(\.clips)
    }

    private func clipCardContent(
        _ clip: Clip,
        isSelected: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            clipThumbnail(clip, isSelected: isSelected)
            clipTimeLabel(clip, isSelected: isSelected)
        }
    }

    private func clipThumbnail(
        _ clip: Clip,
        isSelected: Bool
    ) -> some View {
        Group {
            if let url = model.assetURLs[clip.assetID] {
                MediaThumbnailView(
                    url: url,
                    time: Double(clip.sourceRange.start.num)
                        / Double(clip.sourceRange.start.den)
                )
            } else {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusTag,
                    style: .continuous
                )
                .fill(InstrumentColor.glassDeep.color)
                .overlay(
                    Image(systemName: "film")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(InstrumentColor.smoke.color)
                )
            }
        }
        .frame(height: 72)
        .clipShape(
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusTag,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusTag,
                style: .continuous
            )
            .strokeBorder(
                isSelected
                    ? InstrumentColor.mercury.color(opacity: 0.45)
                    : InstrumentColor.bone.color(opacity: 0.08),
                lineWidth: 1
            )
        }
    }

    private func clipTimeLabel(
        _ clip: Clip,
        isSelected: Bool
    ) -> some View {
        Text(
            String(
                format: "%.2fs",
                Double(clip.destRange.start.num)
                    / Double(clip.destRange.start.den)
            )
        )
        .font(InstrumentTypography.readoutSmall)
        .foregroundStyle(
            isSelected
                ? InstrumentColor.bone.color
                : InstrumentColor.smoke.color
        )
    }

    private func clipCardBackground(isSelected: Bool) -> some View {
        RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        .fill(
            isSelected
                ? InstrumentColor.mercury.color(opacity: 0.14)
                : InstrumentColor.hideBase.color
        )
    }

    private func clipCardBorder(isSelected: Bool) -> some View {
        RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        .strokeBorder(
            isSelected
                ? InstrumentColor.mercury.color(opacity: 0.65)
                : InstrumentColor.edgeLight.color(opacity: 0.28),
            lineWidth: 1
        )
    }

    @ViewBuilder
    private func clipSelectionRail(isSelected: Bool) -> some View {
        if isSelected {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(InstrumentColor.mercury.color)
                .frame(width: 2)
                .padding(.vertical, 6)
        }
    }

    /// Small calibration ruler under the strip header. Decorative only; it
    /// gives the filmstrip the same measured edge as the scope and wheel.
    private var clipStripRuler: some View {
        Canvas { context, size in
            drawClipStripRuler(context: context, size: size)
        }
        .frame(height: 10)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawClipStripRuler(
        context: GraphicsContext,
        size: CGSize
    ) {
        var major = Path()
        var minor = Path()
        var tickX: CGFloat = 7
        var index = 0
        while tickX <= size.width - 7 {
            var tick = Path()
            tick.move(to: CGPoint(x: tickX, y: index % 4 == 0 ? 3.5 : 6))
            tick.addLine(to: CGPoint(x: tickX, y: 9.5))
            if index % 4 == 0 {
                major.addPath(tick)
            } else {
                minor.addPath(tick)
            }
            tickX += 6
            index += 1
        }
        context.stroke(
            minor,
            with: .color(InstrumentColor.smoke.color(opacity: 0.32)),
            lineWidth: 0.5
        )
        context.stroke(
            major,
            with: .color(InstrumentColor.linen.color(opacity: 0.46)),
            lineWidth: 0.75
        )
        var hairline = Path()
        hairline.move(to: CGPoint(x: 0, y: size.height - 0.5))
        hairline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
        context.stroke(hairline, with: .color(EditorPalette.stroke), lineWidth: 1)
    }

    // MARK: - Primaries

    var primaries: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                InstrumentSectionTitle(
                    title: "一级调色",
                    detail: model.selectedClipDescription,
                    eyebrow: "PRIMARIES"
                )
                HStack(alignment: .top, spacing: 14) {
                    wheelColumn
                    if let clip = model.selectedClip {
                        VStack(alignment: .leading, spacing: 8) {
                            ColorClipTab(model: model, clip: clip)
                            Button("匹配上一镜") {
                                Task { await matchPreviousShot(clip) }
                            }
                            .buttonStyle(InstrumentSecondaryButtonStyle())
                            if let matchMessage {
                                Text(matchMessage)
                                    .font(InstrumentTypography.caption)
                                    .foregroundStyle(InstrumentColor.linen.color)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else {
                        InspectorEmptyState()
                    }
                }
            }
            .padding(12)
        }
        .background(EditorPalette.panel)
    }

    private var wheelColumn: some View {
        let color = model.selectedClip?.color ?? .identity
        return VStack(alignment: .leading, spacing: 6) {
            TemperatureTintWheel(color: color) { temperature, tint in
                apply(temperature: temperature, tint: tint)
            }
            .frame(width: 132, height: 132)
            HStack(alignment: .top, spacing: 14) {
                wheelReadout(
                    label: "色温",
                    value: String(format: "%+.2f", color.temperature)
                )
                wheelReadout(
                    label: "色调",
                    value: String(format: "%+.2f", color.tint)
                )
            }
            .frame(width: 132, alignment: .leading)
        }
    }

    private func wheelReadout(
        label: String,
        value: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
            Text(value)
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
        }
    }

    // MARK: - Scopes

    var scopePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            InstrumentSectionTitle(
                title: "示波器",
                detail: scopeScaleLabel,
                eyebrow: "SCOPES"
            )
            HStack(spacing: 8) {
                Picker("示波器", selection: $scopeMode) {
                    ForEach(ScopeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .tint(EditorPalette.accent)
                Button {
                    Task { await refreshScopes() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .help("重新读取当前帧")
                .accessibilityLabel("刷新示波器")
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    InstrumentLamp(
                        color: report == nil
                            ? InstrumentColor.warning
                            : InstrumentColor.phosphor,
                        isOn: report != nil,
                        size: 5
                    )
                    Text(scopeStatusLabel)
                        .font(InstrumentTypography.mono(9, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(
                            report == nil
                                ? InstrumentColor.warning.color
                                : InstrumentColor.phosphor.color(opacity: 0.86)
                        )
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            ScopeView(report: report, mode: scopeMode)
                .frame(maxHeight: .infinity)
            scopeReadout
            if let scopeError {
                HStack(alignment: .top, spacing: 6) {
                    InstrumentLamp(
                        color: InstrumentColor.warning,
                        isOn: true,
                        size: 5
                    )
                    .padding(.top, 4)
                    Text(scopeError)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.warning.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(10)
        .background(InstrumentColor.glass.color)
    }

    private var scopeReadout: some View {
        HStack(spacing: 8) {
            Text(scopeStatsText)
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(scopeGridText)
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var scopeScaleLabel: String {
        switch scopeMode {
        case .waveform:
            "LUMA"
        case .vectorscope:
            "CB / CR"
        }
    }

    private var scopeStatusLabel: String {
        report == nil ? "NO SIGNAL" : "MEASURED"
    }

    private var scopeStatsText: String {
        guard let report else {
            return scopeMode == .waveform
                ? "Y  MIN --  MEAN --  MAX --"
                : "CB/CR  --"
        }
        switch scopeMode {
        case .waveform:
            return String(
                format: "Y  MIN %.2f  MEAN %.2f  MAX %.2f",
                report.minimumLuma,
                report.meanLuma,
                report.maximumLuma
            )
        case .vectorscope:
            return "CB/CR  \(report.pixelCount) PX"
        }
    }

    private var scopeGridText: String {
        guard let report else { return "--" }
        switch scopeMode {
        case .waveform:
            return "\(report.columns) × \(report.levels)"
        case .vectorscope:
            return "\(report.chromaSize) × \(report.chromaSize)"
        }
    }

    // MARK: - Program monitor

    var viewer: some View {
        VStack(alignment: .leading, spacing: 5) {
            viewerHeader
            monitor
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background(InstrumentColor.glassDeep.color)
    }

    private var viewerHeader: some View {
        HStack(alignment: .center, spacing: 7) {
            Text("PROGRAM")
                .font(InstrumentTypography.mono(9, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(InstrumentColor.phosphor.color(opacity: 0.78))
            Text("节目监视器")
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text(model.currentSequenceName)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text(frameRateText)
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(InstrumentColor.cadmium.color)
                    .frame(width: 2, height: 9)
                Text(viewerTimecode(model.editTime))
                    .font(InstrumentTypography.readout)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("播放头 \(viewerTimecode(model.editTime))")
        }
    }

    private var monitor: some View {
        ZStack {
            PlayerSurface(player: model.playback.player)
                .frame(height: 300)
            if let message = model.previewMessage {
                Text(message)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background {
                        RoundedRectangle(
                            cornerRadius: InstrumentMetric.radiusCard,
                            style: .continuous
                        )
                        .fill(InstrumentColor.glassDeep.color.opacity(0.9))
                    }
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: InstrumentMetric.radiusCard,
                            style: .continuous
                        )
                        .strokeBorder(
                            InstrumentColor.edgeLight.color(opacity: 0.4),
                            lineWidth: 1
                        )
                    }
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity)
        .background(InstrumentColor.glass.color)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    InstrumentColor.silverLo.color(opacity: 0.34),
                    lineWidth: 1
                )
        }
        .overlay {
            monitorCornerTicks
        }
    }

    /// Neutral corner registration ticks sit on the glass edge, not the image
    /// content, and never take clicks away from the player.
    private var monitorCornerTicks: some View {
        Canvas { context, size in
            context.stroke(
                monitorCornerPath(in: size),
                with: .color(InstrumentColor.bone.color(opacity: 0.26)),
                lineWidth: 1
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func monitorCornerPath(in size: CGSize) -> Path {
        let inset: CGFloat = 8
        let length: CGFloat = 8
        var corners = Path()
        corners.move(to: CGPoint(x: inset, y: inset + length))
        corners.addLine(to: CGPoint(x: inset, y: inset))
        corners.addLine(to: CGPoint(x: inset + length, y: inset))
        corners.move(to: CGPoint(x: size.width - inset - length, y: inset))
        corners.addLine(to: CGPoint(x: size.width - inset, y: inset))
        corners.addLine(to: CGPoint(x: size.width - inset, y: inset + length))
        corners.move(to: CGPoint(x: inset, y: size.height - inset - length))
        corners.addLine(to: CGPoint(x: inset, y: size.height - inset))
        corners.addLine(to: CGPoint(x: inset + length, y: size.height - inset))
        corners.move(
            to: CGPoint(x: size.width - inset - length, y: size.height - inset)
        )
        corners.addLine(to: CGPoint(x: size.width - inset, y: size.height - inset))
        corners.addLine(
            to: CGPoint(x: size.width - inset, y: size.height - inset - length)
        )
        return corners
    }

    private var frameRateText: String {
        let fps = Double(model.project.frameRate.num)
            / Double(model.project.frameRate.den)
        return fps == fps.rounded()
            ? String(format: "%.0f FPS", fps)
            : String(format: "%.2f FPS", fps)
    }

    private func viewerTimecode(_ seconds: Double) -> String {
        let fps = Double(model.project.frameRate.num)
            / Double(model.project.frameRate.den)
        return TimelineTimecode.string(seconds: seconds, frameRate: fps)
    }
}
