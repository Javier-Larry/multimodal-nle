import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Inspector-facing setters. Every one goes through the same snapshot and
    /// preview-rebuild path as the timeline buttons, so a slider drag is just
    /// as undoable as a trim.
    public func setSelectedClipTransform(_ transform: ClipTransform) {
        applyClipEdit(message: "已修改选中片段的变换。") { project, clipID in
            try project.settingClipTransform(clipID, transform: transform)
        }
    }

    public func setSelectedClipBlendMode(_ blendMode: ClipBlendMode) {
        applyClipEdit(message: "已修改混合模式。") { project, clipID in
            try project.settingClipBlendMode(clipID, blendMode: blendMode)
        }
    }

    public func setSelectedClipColor(_ color: ClipColorGrade) {
        applyClipEdit(message: "已修改调色。") { project, clipID in
            try project.settingClipColor(clipID, color: color)
        }
    }

    public func setSelectedClipColorCurves(_ curves: ClipColorCurves?) {
        guard let clip = selectedClip,
              let color = try? ClipColorGrade(
                exposure: clip.color.exposure,
                contrast: clip.color.contrast,
                saturation: clip.color.saturation,
                temperature: clip.color.temperature,
                tint: clip.color.tint,
                lift: clip.color.lift,
                gamma: clip.color.gamma,
                gain: clip.color.gain,
                curves: curves
              )
        else {
            fail("无法设置 RGB 曲线。")
            return
        }
        applyClipEdit(message: "已修改 RGB 曲线。") { project, clipID in
            try project.settingClipColor(clipID, color: color)
        }
    }

    public func setSelectedClipLUT(_ lut: ClipLUT?) {
        applyClipEdit(message: lut == nil ? "已清除 LUT。" : "已应用 LUT。") { project, clipID in
            try project.settingClipLUT(clipID, lut: lut)
        }
    }

    public func setSelectedClipChromaKey(_ chromaKey: ClipChromaKey?) {
        applyClipEdit(message: chromaKey == nil ? "已关闭抠像。" : "已更新抠像。") { project, clipID in
            try project.settingClipChromaKey(clipID, chromaKey: chromaKey)
        }
    }

    public func setSelectedClipSecondaryGrade(_ secondary: ClipSecondaryGrade?) {
        applyClipEdit(
            message: secondary == nil ? "已关闭二级限定器。" : "已更新二级限定器。"
        ) { project, clipID in
            try project.settingClipSecondaryGrade(clipID, secondaryGrade: secondary)
        }
    }

    public func setSelectedClipMasks(_ masks: [ClipMask]) {
        applyClipEdit(message: "已更新遮罩。") { project, clipID in
            try project.settingClipMasks(clipID, masks: masks)
        }
    }

    public func setSelectedClipEffects(_ effects: [ClipEffect]) {
        applyClipEdit(
            message: effects.isEmpty ? "已清除特效。" : "已更新特效。"
        ) { project, clipID in
            try project.settingClipEffects(clipID, effects: effects)
        }
    }

    public func setSelectedClipTransition(_ transition: Transition?) {
        applyClipEdit(message: transition == nil ? "已清除转场。" : "已设置转场。") { project, clipID in
            try project.settingClipTransition(clipID, transition: transition)
        }
    }

    /// A transition needs the next video clip to start exactly at this clip's
    /// end; the inspector disables the controls otherwise.
    public var nextClipAfterSelected: Clip? {
        guard
            let clipID = selectedClipID,
            let track = tracks.first(where: { $0.clips.contains { $0.id == clipID } }),
            let index = track.clips.firstIndex(where: { $0.id == clipID }),
            index + 1 < track.clips.count
        else {
            return nil
        }
        let current = track.clips[index]
        let next = track.clips[index + 1]
        return next.destRange.start == current.destRange.end ? next : nil
    }

    public var canApplyTransition: Bool {
        guard let clip = selectedClip, let next = nextClipAfterSelected else {
            return false
        }
        return clip.sourceKind != .sequence && next.sourceKind != .sequence
    }

    public struct MediaAssetInfo: Identifiable, Sendable {
        public let id: AssetID
        public let name: String

        public init(id: AssetID, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// Imported media for the library sidebar. The synthetic sample has no
    /// URLs, so it intentionally never appears here.
    public var mediaAssets: [MediaAssetInfo] {
        assetURLs
            .map { MediaAssetInfo(id: $0.key, name: $0.value.lastPathComponent) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func setSelectedClipAudioMode(_ mode: ClipAudioMode) {
        applyClipEdit(message: mode == .muted ? "已静音原声。" : "已恢复原声。") { project, clipID in
            try project.settingClipAudioMode(clipID, audioMode: mode)
        }
    }
}
