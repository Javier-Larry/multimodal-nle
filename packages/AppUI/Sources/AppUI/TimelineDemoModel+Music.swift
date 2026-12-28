import AVFoundation
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    public nonisolated static func isAudioFile(_ url: URL) -> Bool {
        ["m4a", "mp3", "wav", "aiff", "aif", "aac", "flac"]
            .contains(url.pathExtension.lowercased())
    }

    /// Imports a music file without adding a clip to the timeline. The AI
    /// template planner uses it as the music bed and for beat detection.
    public func importMusic(from url: URL) async {
        guard Self.isAudioFile(url) else {
            fail("这个文件不是音频。")
            return
        }
        do {
            let asset = AVURLAsset(url: url)
            let time = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(time)
            guard seconds.isFinite, seconds > 0,
                  let duration = EditTime.time(seconds: seconds) else {
                fail("无法读取音频时长。")
                return
            }
            let assetID = AssetID()
            musicAssets[assetID] = url
            musicDurations[assetID] = duration
            succeed("已添加音乐 \(url.lastPathComponent)。在 AI 对话里选择它。")
        } catch {
            fail("读取音频失败：\(error.localizedDescription)")
        }
    }
}
