import RenderPipeline
import SwiftUI
import TimelineCore

struct ColorPage: View {
    @ObservedObject var model: TimelineDemoModel
    @State private var report: ScopeReport?
    @State private var scopeMode: ScopeMode = .waveform
    @State private var scopeError: String?

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                clipStrip
                    .frame(minWidth: 150, idealWidth: 168, maxWidth: 190)
                VStack(spacing: 0) {
                    viewer
                    TransportBar(model: model)
                        .padding(.horizontal, 12)
                }
                .frame(minWidth: 560)
                EffectChainView(clip: model.selectedClip)
                    .padding(10)
                    .frame(minWidth: 240, idealWidth: 270, maxWidth: 300)
                    .background(EditorPalette.panel)
            }
            .frame(minHeight: 300, idealHeight: 380)
            Divider().overlay(EditorPalette.stroke)
            HSplitView {
                primaries
                    .frame(minWidth: 560)
                scopePanel
                    .frame(minWidth: 320, idealWidth: 380, maxWidth: 460)
            }
            .frame(minHeight: 250, idealHeight: 300)
        }
        .background(EditorPalette.background)
        .task(id: scopeKey) {
            try? await Task.sleep(for: .milliseconds(220))
            await refreshScopes()
        }
    }

    private var clipStrip: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("片段")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.videoTracks.flatMap(\.clips), id: \.id) { clip in
                        clipCard(clip)
                    }
                }
                .padding(8)
            }
        }
        .background(EditorPalette.panel)
    }

    private func clipCard(_ clip: Clip) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let url = model.assetURLs[clip.assetID] {
                    MediaThumbnailView(
                        url: url,
                        time: Double(clip.sourceRange.start.num)
                            / Double(clip.sourceRange.start.den)
                    )
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(EditorPalette.panelRaised)
                        .overlay(
                            Image(systemName: "film")
                                .foregroundStyle(EditorPalette.tertiaryText)
                        )
                }
            }
            .frame(height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            Text(String(format: "%.2fs", Double(clip.destRange.start.num) / Double(clip.destRange.start.den)))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(EditorPalette.tertiaryText)
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    clip.id == model.selectedClipID
                        ? EditorPalette.accentSoft
                        : Color.white.opacity(0.03)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    clip.id == model.selectedClipID
                        ? EditorPalette.accent.opacity(0.7)
                        : Color.clear
                )
        )
        .onTapGesture {
            model.selectClip(clip.id)
        }
    }

    private var viewer: some View {
        ZStack {
            PlayerSurface(player: model.playback.player)
                .frame(height: 300)
            if model.previewMessage != nil {
                Text(model.previewMessage ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(12)
                    .background(
                        Color.black.opacity(0.6),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .padding(12)
    }

    private var primaries: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 14) {
                TemperatureTintWheel(
                    color: model.selectedClip?.color ?? .identity
                ) { temperature, tint in
                    apply(temperature: temperature, tint: tint)
                }
                .frame(width: 132, height: 132)
                if let clip = model.selectedClip {
                    ColorClipTab(model: model, clip: clip)
                } else {
                    InspectorEmptyState()
                }
            }
            .padding(12)
        }
        .background(EditorPalette.panel)
    }

    private var scopePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("示波器", selection: $scopeMode) {
                    ForEach(ScopeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Button {
                    Task { await refreshScopes() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
            }
            ScopeView(report: report, mode: scopeMode)
                .frame(maxHeight: .infinity)
            if let scopeError {
                Text(scopeError)
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(EditorPalette.panel)
    }

    private var scopeKey: String {
        "\(model.selectedClipID?.description ?? "none")-\(Int(model.editTime * 2))"
    }

    private func apply(temperature: Double, tint: Double) {
        guard let clip = model.selectedClip else { return }
        let base = clip.color
        guard
            let color = try? ClipColorGrade(
                exposure: base.exposure,
                contrast: base.contrast,
                saturation: base.saturation,
                temperature: temperature,
                tint: tint
            )
        else {
            return
        }
        model.setSelectedClipColor(color)
    }

    private func refreshScopes() async {
        guard
            let sequence = model.currentSequence,
            !model.assetURLs.isEmpty
        else {
            report = nil
            scopeError = "导入真实素材后可读取示波器。"
            return
        }
        do {
            let plan = try CompositionPlan.make(sequence: sequence)
            let settings = try RenderSettings(
                width: 640,
                height: 360,
                frameRate: model.project.frameRate
            )
            let time = (try? RationalTime(
                num: Int64((model.editTime * 600).rounded()),
                den: 600
            )) ?? .zero
            let buffer = try await FrameSampler().bgraFrame(
                plan: plan,
                assets: model.assetURLs,
                settings: settings,
                at: time
            )
            report = try ScopeAnalyzer.analyze(
                pixelBuffer: buffer,
                columns: 128,
                levels: 96,
                chromaSize: 64
            )
            scopeError = nil
        } catch {
            report = nil
            scopeError = "示波器不可用：\(error.localizedDescription)"
        }
    }
}
