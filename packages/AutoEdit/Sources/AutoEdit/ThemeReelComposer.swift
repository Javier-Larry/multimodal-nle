// swiftlint:disable file_length
import EditTools
import Foundation
import TimelineCore

public struct ThemeReelRequest: Sendable {
    public let title: String
    public let style: EditStyle
    public let pacing: EditPacing
    public let editPlan: EditPlan
    public let captions: [ThemeCaptionLine]
    /// Optional: a cut without a soundtrack is valid; when supplied, the
    /// track must exist and cover the whole cut.
    public let musicAssetID: AssetID?
    /// Optional explicit subtitle look (font, size, colour, stroke, box,
    /// placement). When nil the composer derives one from `style`.
    public let textStyle: SubtitleStyle?

    public init(
        title: String,
        style: EditStyle,
        pacing: EditPacing,
        editPlan: EditPlan,
        captions: [ThemeCaptionLine],
        musicAssetID: AssetID?,
        textStyle: SubtitleStyle? = nil
    ) {
        self.title = title
        self.style = style
        self.pacing = pacing
        self.editPlan = editPlan
        self.captions = captions
        self.musicAssetID = musicAssetID
        self.textStyle = textStyle
    }
}

public struct ThemeReelResult: Sendable {
    public let plan: TemplatePlan
    public let score: TemplateScore
    public let gateFailures: [String]
    public let captionsEnabled: Bool
    public let captionCount: Int

    public init(
        plan: TemplatePlan,
        score: TemplateScore,
        gateFailures: [String],
        captionsEnabled: Bool,
        captionCount: Int
    ) {
        self.plan = plan
        self.score = score
        self.gateFailures = gateFailures
        self.captionsEnabled = captionsEnabled
        self.captionCount = captionCount
    }
}

public enum ThemeReelError: Error, LocalizedError, Equatable, Sendable {
    case emptyShots
    case unknownAsset
    case musicMissing
    case musicTooShort
    case invalidDuration
    case invalidCaption(Int)

    public var errorDescription: String? {
        switch self {
        case .emptyShots:
            "主题成片没有可用镜头。请先导入视频或照片素材。"
        case .unknownAsset:
            "剪辑计划引用了工程里不存在的素材。"
        case .musicMissing:
            "主题成片需要一段已导入的配乐。"
        case .musicTooShort:
            "所选配乐短于成片时长；请换一首更长的配乐，或缩短成片。"
        case .invalidDuration:
            "镜头时长无法组成合法的成片时间线。"
        case let .invalidCaption(index):
            "字幕引用了无效或重复的镜头 \(index)。"
        }
    }
}

/// Turns a cloud visual plan into an editable template plan. This is only an
/// internal compiler input: "主题成片" is not exposed as a template preset.
public enum ThemeReelComposer {
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    public static func compose(
        _ request: ThemeReelRequest,
        catalog: MediaCatalog,
        frameRate: RationalTime
    ) throws -> ThemeReelResult {
        let shots = request.editPlan.shots
        guard !shots.isEmpty else { throw ThemeReelError.emptyShots }
        let music: MediaAsset?
        if let musicAssetID = request.musicAssetID {
            guard let asset = catalog.asset(musicAssetID) else {
                throw ThemeReelError.musicMissing
            }
            guard asset.duration >= request.editPlan.targetDuration else {
                throw ThemeReelError.musicTooShort
            }
            music = asset
        } else {
            music = nil
        }

        var speech: [TemplateClip] = []
        var destinations: [TimeRange] = []
        var cursor = RationalTime.zero
        for (index, shot) in shots.enumerated() {
            guard let asset = catalog.asset(shot.assetID) else {
                throw ThemeReelError.unknownAsset
            }
            guard shot.duration > .zero, shot.sourceIn >= .zero else {
                throw ThemeReelError.invalidDuration
            }
            let sourceEnd: RationalTime
            let sourceRange: TimeRange
            let destination: TimeRange
            do {
                sourceEnd = try shot.sourceIn + shot.duration
                sourceRange = try TimeRange(start: shot.sourceIn, end: sourceEnd)
                destination = try TimeRange(
                    start: cursor,
                    end: try cursor + shot.duration
                )
            } catch {
                throw ThemeReelError.invalidDuration
            }
            guard sourceEnd <= asset.duration else {
                throw ThemeReelError.invalidDuration
            }
            let kind: ClipSourceKind = asset.kind == .image ? .image : .video
            speech.append(
                TemplateClip(
                    assetID: shot.assetID,
                    sourceRange: sourceRange,
                    destRange: destination,
                    kind: kind,
                    motion: motion(for: kind, index: index, pacing: request.pacing),
                    muted: true,
                    baseScale: asset.kind == .image ? fillScale(asset) : 1
                )
            )
            destinations.append(destination)
            cursor = destination.end
        }
        guard cursor == request.editPlan.targetDuration else {
            throw ThemeReelError.invalidDuration
        }

        let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var texts: [TemplateTextClip] = []
        if let range = titleRange(
            firstShot: shots[0].duration,
            total: request.editPlan.targetDuration
        ) {
            texts.append(
                TemplateTextClip(
                    content: title.isEmpty ? "主题成片" : title,
                    destRange: range,
                    role: .title,
                    positionY: -0.16,
                    entrance: .fade
                )
            )
        }

        var subtitles: [TemplateTextClip] = []
        var seen = Set<Int>()
        // Subtitles follow the edit's style (lower third, theme-appropriate
        // weight/contrast) unless the requester passed an explicit override.
        // Titles keep their legacy centred look and are not touched here.
        let subtitleStyle = request.textStyle ?? SubtitleStyle.style(for: request.style)
        for line in request.captions.sorted(by: { $0.shotIndex < $1.shotIndex }) {
            guard destinations.indices.contains(line.shotIndex),
                  seen.insert(line.shotIndex).inserted else {
                throw ThemeReelError.invalidCaption(line.shotIndex)
            }
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            subtitles.append(
                contentsOf: SubtitleBuilder.split(
                    text: text,
                    destination: destinations[line.shotIndex],
                    maxCharacters: 16,
                    positionY: subtitleStyle.positionY,
                    style: subtitleStyle
                )
            )
        }

        let plan = TemplatePlan(
            title: title.isEmpty ? "主题成片" : title,
            template: .vlog,
            speech: speech,
            overlays: [],
            texts: texts,
            subtitles: subtitles,
            musicAssetID: music?.id,
            duckMusic: false,
            totalDuration: request.editPlan.targetDuration,
            warnings: []
        )
        let score = TemplateEvaluator.evaluate(plan: plan)
        return ThemeReelResult(
            plan: plan,
            score: score,
            gateFailures: score.technicalPass ? [] : score.issues,
            captionsEnabled: !subtitles.isEmpty,
            captionCount: request.captions.count
        )
    }

    private static func motion(
        for kind: ClipSourceKind,
        index: Int,
        pacing: EditPacing
    ) -> MotionRecipe {
        if kind == .image { return .kenBurns }
        switch pacing {
        case .fastCut:
            return index % 2 == 0 ? .pushIn : .panRight
        case .moderate:
            return index % 2 == 0 ? .pushIn : .panLeft
        case .slowBurn:
            return .pushIn
        }
    }

    private static func fillScale(_ asset: MediaAsset) -> Double {
        guard let size = asset.pixelSize,
              size.width > 0,
              size.height > 0 else {
            return 1
        }
        let imageAspect = size.width / size.height
        let renderAspect = 16.0 / 9.0
        return imageAspect > renderAspect
            ? imageAspect / renderAspect
            : renderAspect / imageAspect
    }

    private static func titleRange(
        firstShot: RationalTime,
        total: RationalTime
    ) -> TimeRange? {
        let shotSeconds = EditTime.seconds(firstShot)
        let totalSeconds = EditTime.seconds(total)
        let start = min(0.15, max(0, totalSeconds - 0.3))
        let wanted = min(2.6, max(0.8, shotSeconds - 0.15))
        let duration = min(wanted, max(0.2, totalSeconds - start))
        guard let startTime = EditTime.time(seconds: start, denominator: 1000),
              let durationTime = EditTime.time(
                seconds: duration,
                denominator: 1000
              ),
              let range = try? TimeRange(
                start: startTime,
                end: try startTime + durationTime
              ) else {
            return nil
        }
        return range
    }
}

/// A deterministic, editable look for theme cuts, plus short music fades.
/// Every change is written into ordinary clips, so the colour and audio pages
/// can still edit or undo it.
public enum ThemeReelLook {
    public static func applying(
        _ style: EditStyle,
        to sequence: Sequence
    ) throws -> Sequence {
        let grade = grade(for: style)
        var tracks: [Track] = []
        for track in sequence.tracks {
            if track.kind == .video, let grade {
                let clips = try track.clips.map { clip -> Clip in
                    guard clip.sourceKind == .video || clip.sourceKind == .image else {
                        return clip
                    }
                    // The look is best-effort polish. Keep the original clip
                    // if a grade can never make it invalid or fail the cut.
                    return (try? recolored(clip, color: grade)) ?? clip
                }
                tracks.append(
                    try Track(
                        id: track.id,
                        kind: track.kind,
                        name: track.name,
                        isMuted: track.isMuted,
                        isHidden: track.isHidden,
                        isLocked: track.isLocked,
                        clips: clips
                    )
                )
            } else if track.kind == .audio {
                let clips = track.clips.map {
                    (try? withMusicFades($0)) ?? $0
                }
                tracks.append(
                    try Track(
                        id: track.id,
                        kind: track.kind,
                        name: track.name,
                        isMuted: track.isMuted,
                        isHidden: track.isHidden,
                        isLocked: track.isLocked,
                        clips: clips
                    )
                )
            } else {
                tracks.append(track)
            }
        }
        return try Sequence(
            id: sequence.id,
            name: sequence.name,
            frameRate: sequence.frameRate,
            tracks: tracks,
            markers: sequence.markers
        )
    }

    public static func grade(for style: EditStyle) -> ClipColorGrade? {
        let exposure: Double
        let contrast: Double
        let saturation: Double
        let temperature: Double
        switch style {
        case .energetic:
            exposure = 0.01
            contrast = 0.08
            saturation = 1.05
            temperature = 0.02
        case .cinematic:
            exposure = -0.04
            contrast = 0.14
            saturation = 0.92
            temperature = -0.08
        case .vlog:
            return nil
        case .documentary:
            exposure = 0
            contrast = 0.05
            saturation = 0.96
            temperature = -0.02
        }
        return try? ClipColorGrade(
            exposure: exposure,
            contrast: contrast,
            saturation: saturation,
            temperature: temperature
        )
    }

    private static func recolored(_ clip: Clip, color: ClipColorGrade) throws -> Clip {
        try Clip(
            id: clip.id,
            assetID: clip.assetID,
            sourceKind: clip.sourceKind,
            text: clip.text,
            nestedSequenceID: clip.nestedSequenceID,
            sourceRange: clip.sourceRange,
            destRange: clip.destRange,
            audioMode: clip.audioMode,
            speed: clip.speed,
            transform: clip.transform,
            blendMode: clip.blendMode,
            transitionOut: clip.transitionOut,
            animation: clip.animation,
            audio: clip.audio,
            color: color,
            lut: clip.lut,
            chromaKey: clip.chromaKey,
            secondaryGrade: clip.secondaryGrade,
            masks: clip.masks
        )
    }

    private static func withMusicFades(_ clip: Clip) throws -> Clip {
        let duration = EditTime.seconds(clip.destRange.duration)
        guard duration > 0.5 else { return clip }
        let fadeIn = min(0.4, duration * 0.2)
        let fadeOut = min(0.8, duration * 0.25)
        guard let fadeInTime = EditTime.time(seconds: fadeIn, denominator: 1000),
              let fadeOutTime = EditTime.time(seconds: fadeOut, denominator: 1000)
        else {
            return clip
        }
        let audio = try ClipAudioSettings(
            gain: clip.audio.gain,
            fadeIn: fadeInTime,
            fadeOut: fadeOutTime,
            volumeKeyframes: clip.audio.volumeKeyframes
        )
        return try Clip(
            id: clip.id,
            assetID: clip.assetID,
            sourceKind: clip.sourceKind,
            text: clip.text,
            nestedSequenceID: clip.nestedSequenceID,
            sourceRange: clip.sourceRange,
            destRange: clip.destRange,
            audioMode: clip.audioMode,
            speed: clip.speed,
            transform: clip.transform,
            blendMode: clip.blendMode,
            transitionOut: clip.transitionOut,
            animation: clip.animation,
            audio: audio,
            color: clip.color,
            lut: clip.lut,
            chromaKey: clip.chromaKey,
            secondaryGrade: clip.secondaryGrade,
            masks: clip.masks
        )
    }
}
