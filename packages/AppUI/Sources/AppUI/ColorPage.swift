import RenderPipeline
import SwiftUI
import TimelineCore

struct ColorPage: View {
    @ObservedObject var model: TimelineDemoModel
    @State private var report: ScopeReport?
    @State private var scopeMode: ScopeMode = .waveform
    @State private var scopeError: String?
    @State private var matchMessage: String?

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
                    VStack(alignment: .leading, spacing: 8) {
                        ColorClipTab(model: model, clip: clip)
                        Button("匹配上一镜") {
                            Task { await matchPreviousShot(clip) }
                        }
                        .controlSize(.small)
                        if let matchMessage {
                            Text(matchMessage)
                                .font(.system(size: 9))
                                .foregroundStyle(EditorPalette.tertiaryText)
                        }
                    }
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

    private func matchPreviousShot(_ clip: Clip) async {
        guard let targetClip = previousClip(for: clip) else { return }
        do {
            let plan = try model.compositionPlan()
            let settings = try RenderSettings(
                width: 160,
                height: 90,
                frameRate: model.project.frameRate
            )
            let sampler = FrameSampler()
            let source = try await sample(
                clip,
                plan: plan,
                assets: model.assetURLs,
                settings: settings,
                sampler: sampler
            )
            let target = try await sample(
                targetClip,
                plan: plan,
                assets: model.assetURLs,
                settings: settings,
                sampler: sampler
            )
            let color = try ShotMatcher.match(
                source,
                to: target,
                base: clip.color
            )
            model.setSelectedClipColor(color)
            matchMessage = String(
                format: "已匹配上一镜：曝光 %+.2f，通道倍率 %.2f/%.2f/%.2f",
                color.exposure,
                color.gain.red,
                color.gain.green,
                color.gain.blue
            )
        } catch {
            matchMessage = "匹配失败：\(error.localizedDescription)"
        }
    }

    private func previousClip(for clip: Clip) -> Clip? {
        guard let track = model.tracks.first(where: {
            $0.clips.contains { $0.id == clip.id }
        }) else {
            matchMessage = "找不到当前片段所在轨道。"
            return nil
        }
        let sorted = track.clips.sorted {
            $0.destRange.start < $1.destRange.start
        }
        guard let index = sorted.firstIndex(where: { $0.id == clip.id }),
              index > 0 else {
            matchMessage = "这条轨道上没有上一镜。"
            return nil
        }
        return sorted[index - 1]
    }

    private func sample(
        _ clip: Clip,
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: RenderSettings,
        sampler: FrameSampler
    ) async throws -> ShotColorStats {
        let midpoint = try clip.destRange.start
            + RationalTime(
                num: clip.destRange.duration.num,
                den: clip.destRange.duration.den * 2
            )
        let buffer = try await sampler.bgraFrame(
            plan: plan,
            assets: assets,
            settings: settings,
            at: midpoint
        )
        guard let stats = FrameColorStats.average(of: buffer) else {
            throw ColorMatchError.emptyFrame
        }
        return stats
    }

    private enum ColorMatchError: Error {
        case emptyFrame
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
            let plan = try model.compositionPlan()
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
