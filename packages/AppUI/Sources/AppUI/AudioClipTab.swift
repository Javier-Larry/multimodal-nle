import SwiftUI
import TimelineCore

struct AudioClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var gain = 1.0
    @State private var fadeIn = 0.0
    @State private var fadeOut = 0.0

    var body: some View {
        VStack(spacing: 10) {
            gainSection
            silenceSection
            automationSection
        }
        .onAppear(perform: sync)
        .onChange(of: clip.id) { _, _ in sync() }
        .onChange(of: clip.audio) { _, _ in sync() }
    }

    private var gainSection: some View {
        InspectorSection("音量与淡化") {
            InspectorSlider(
                "增益",
                range: 0...1,
                value: gain,
                format: { String(format: "%.0f%%", $0 * 100) },
                onCommit: { value in
                    gain = value
                    commit()
                }
            )
            InspectorSlider(
                "淡入",
                range: 0...fadeLimit,
                value: fadeIn,
                format: { String(format: "%.2fs", $0) },
                onCommit: { value in
                    fadeIn = value
                    commit()
                }
            )
            InspectorSlider(
                "淡出",
                range: 0...fadeLimit,
                value: fadeOut,
                format: { String(format: "%.2fs", $0) },
                onCommit: { value in
                    fadeOut = value
                    commit()
                }
            )
            HStack(spacing: 8) {
                Button("清除音量自动化") {
                    clearAutomation()
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .disabled(clip.audio.volumeKeyframes.isEmpty)
                Spacer(minLength: 0)
            }
            InspectorHint("增益是线性 0…100%；正 dB 需要 DSP，暂不提供。")
        }
    }

    private var silenceSection: some View {
        InspectorSection("静音检测") {
            Button {
                Task { await model.removeSilenceFromSelectedClip() }
            } label: {
                Label(
                    model.isAnalyzing ? "正在分析…" : "删除静音（ripple）",
                    systemImage: "scissors"
                )
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
            .disabled(
                model.isAnalyzing
                    || clip.sourceKind != .video
                    || model.assetURLs[clip.assetID] == nil
            )
            InspectorHint("分析 RMS 包络，把静音段从整个序列所有轨道剪掉并收起间隙，可 undo。")
        }
    }

    private var automationSection: some View {
        InspectorSection("自动化") {
            if clip.audio.volumeKeyframes.isEmpty {
                InspectorHint("没有音量关键帧。")
            } else {
                automationReadout
            }
        }
    }

    private var automationReadout: some View {
        VStack(spacing: 0) {
            ForEach(clip.audio.volumeKeyframes.indices, id: \.self) { index in
                let keyframe = clip.audio.volumeKeyframes[index]
                if index > 0 {
                    Rectangle()
                        .fill(InstrumentColor.edgeLight.color(opacity: 0.24))
                        .frame(height: 1)
                }
                HStack(spacing: 8) {
                    Text(timeText(keyframe.time))
                        .foregroundStyle(InstrumentColor.linen.color)
                    Spacer(minLength: 0)
                    Text(String(format: "%.0f%%", keyframe.gain * 100))
                        .foregroundStyle(InstrumentColor.bone.color)
                }
                .font(InstrumentTypography.readout)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            }
        }
        .background(
            InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 6)
        )
    }

    private var fadeLimit: Double {
        min(2, max(0.01, Double(clip.destRange.duration.num) / Double(clip.destRange.duration.den)))
    }

    private func commit() {
        guard
            let audio = try? ClipAudioSettings(
                gain: gain,
                fadeIn: clampedTime(fadeIn),
                fadeOut: clampedTime(fadeOut),
                volumeKeyframes: clip.audio.volumeKeyframes
            )
        else {
            model.fail("音频参数超出范围。")
            return
        }
        model.setSelectedClipAudio(audio)
    }

    private func clearAutomation() {
        guard
            let audio = try? ClipAudioSettings(
                gain: gain,
                fadeIn: clampedTime(fadeIn),
                fadeOut: clampedTime(fadeOut),
                volumeKeyframes: []
            )
        else {
            return
        }
        model.setSelectedClipAudio(audio)
    }

    private func clampedTime(_ seconds: Double) -> RationalTime {
        let value = (try? RationalTime(num: Int64((seconds * 600).rounded()), den: 600)) ?? .zero
        return min(value, clip.destRange.duration)
    }

    private func sync() {
        gain = clip.audio.gain
        fadeIn = seconds(clip.audio.fadeIn)
        fadeOut = seconds(clip.audio.fadeOut)
    }

    private func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }

    private func timeText(_ time: RationalTime) -> String {
        String(format: "%.2fs", seconds(time))
    }
}
