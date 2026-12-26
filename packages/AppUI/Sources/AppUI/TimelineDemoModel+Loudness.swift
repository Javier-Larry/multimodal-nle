import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Measures the selected clip's source audio with EBU R128. This only
    /// reports numbers: normalisation that boosts above unity needs a real
    /// DSP stage and is intentionally not applied here.
    public func analyzeSelectedClipLoudness() async {
        guard !isMeasuringLoudness else { return }
        guard
            let clip = selectedClip,
            clip.sourceKind == .video,
            let url = assetURLs[clip.assetID]
        else {
            fail("先选中一个带音频的片段（视频或音频素材）。")
            return
        }
        isMeasuringLoudness = true
        defer { isMeasuringLoudness = false }
        do {
            let report = try await LoudnessAnalyzer.analyze(url: url)
            clipLoudness = report
            loudnessClipID = clip.id
            succeed("响度测量完成。")
        } catch LoudnessAnalyzerError.noAudioTrack {
            fail("这个素材没有音频轨。")
        } catch {
            fail("响度测量失败：\(error)")
        }
    }
}

extension TimelineDemoModel {
    /// Attenuates the selected clip's audio gain toward `target` LUFS. Positive
    /// gain is refused because AVAudioMix cannot boost; the user is told why.
    public func normalizeSelectedClipLoudness(target: Double = -14) async {
        guard !isMeasuringLoudness else { return }
        guard
            let clip = selectedClip,
            clip.sourceKind == .video,
            let url = assetURLs[clip.assetID]
        else {
            fail("先选中一个带音频的片段（视频或音频素材）。")
            return
        }
        isMeasuringLoudness = true
        defer { isMeasuringLoudness = false }
        do {
            let report = try await LoudnessAnalyzer.analyze(url: url)
            clipLoudness = report
            loudnessClipID = clip.id
            guard let attenuation = report.attenuationGain(toTarget: target) else {
                if report.integratedLoudness > target {
                    fail(String(
                        format: "需要 +%.1f dB 提升，当前只支持衰减（需真正 DSP 增益级）。",
                        target - report.integratedLoudness
                    ))
                } else {
                    fail("片段响度已不高于目标（或无法测量），无需衰减。")
                }
                return
            }
            guard selectedClipID == clip.id else { return }
            let audio = try ClipAudioSettings(
                gain: clip.audio.gain * attenuation,
                fadeIn: clip.audio.fadeIn,
                fadeOut: clip.audio.fadeOut,
                volumeKeyframes: clip.audio.volumeKeyframes
            )
            applyClipEdit(message: String(
                format: "已衰减 %.1f dB 到 %.0f LUFS。",
                report.integratedLoudness - target,
                target
            )) { project, clipID in
                try project.settingClipAudio(clipID, audio: audio)
            }
        } catch {
            fail("响度归一化失败：\(error)")
        }
    }
}
