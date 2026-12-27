import EditTools
import Foundation
import TimelineCore

extension TemplatePlanner {
    struct VlogLayout {
        let clips: [TemplateClip]
        let outroStart: Double
        let warnings: [String]
    }

    func vlogPlan(
        request: TemplateRequest,
        catalog: MediaCatalog,
        beats: BeatGrid?
    ) throws -> TemplatePlan {
        let visuals = visualAssets(
            catalog: catalog,
            talkID: nil,
            musicID: request.musicAssetID
        )
        guard !visuals.isEmpty else {
            throw EditPlanError.noUsableAssets
        }
        let introSeconds = 1.6
        let outroSeconds = 2.0
        let layout = vlogLayout(
            request: request,
            visuals: visuals,
            beats: beats,
            introSeconds: introSeconds,
            outroSeconds: outroSeconds
        )
        let total = layout.outroStart + outroSeconds
        guard let totalTime = EditTime.time(seconds: total) else {
            throw NarrativeError.invalidTime
        }
        let texts = try vlogTexts(
            request: request,
            introSeconds: introSeconds,
            outroStart: layout.outroStart,
            outroSeconds: outroSeconds
        )
        return TemplatePlan(
            title: request.title,
            template: .vlog,
            speech: layout.clips,
            overlays: [],
            texts: texts,
            musicAssetID: request.musicAssetID,
            totalDuration: totalTime,
            warnings: layout.warnings
        )
    }

    func promoPlan(
        request: TemplateRequest,
        catalog: MediaCatalog,
        beats: BeatGrid?
    ) throws -> TemplatePlan {
        let visuals = visualAssets(
            catalog: catalog,
            talkID: nil,
            musicID: request.musicAssetID
        )
        guard !visuals.isEmpty else {
            throw EditPlanError.noUsableAssets
        }
        let introSeconds = 1.4
        let outroSeconds = 1.8
        let layout = vlogLayout(
            request: request,
            visuals: visuals,
            beats: beats,
            introSeconds: introSeconds,
            outroSeconds: outroSeconds
        )
        let total = layout.outroStart + outroSeconds
        guard let totalTime = EditTime.time(seconds: total) else {
            throw NarrativeError.invalidTime
        }
        return TemplatePlan(
            title: request.title,
            template: .promo,
            speech: layout.clips,
            overlays: [],
            texts: try promoTexts(
                request: request,
                introSeconds: introSeconds,
                outroStart: layout.outroStart,
                outroSeconds: outroSeconds
            ),
            musicAssetID: request.musicAssetID,
            totalDuration: totalTime,
            warnings: layout.warnings
        )
    }

    private func promoTexts(
        request: TemplateRequest,
        introSeconds: Double,
        outroStart: Double,
        outroSeconds: Double
    ) throws -> [TemplateTextClip] {
        guard let introRange = range(
            start: 0.2,
            duration: introSeconds - 0.1
        ), let outroRange = range(
            start: outroStart + 0.2,
            duration: outroSeconds - 0.2
        ) else {
            throw NarrativeError.invalidTime
        }
        var texts = [
            TemplateTextClip(
                content: request.title,
                destRange: introRange,
                role: .title,
                positionY: -0.16,
                entrance: request.typewriterTitle ? .typewriter : .slideUp
            )
        ]
        let tagline = request.tagline.trimmingCharacters(in: .whitespaces)
        if !tagline.isEmpty,
           let taglineRange = range(start: introSeconds + 0.15, duration: 2.2) {
            texts.append(
                TemplateTextClip(
                    content: tagline,
                    destRange: taglineRange,
                    role: .chapter,
                    positionY: 0,
                    entrance: .fade
                )
            )
        }
        texts.append(
            TemplateTextClip(
                content: "了解更多",
                destRange: outroRange,
                role: .outro,
                positionY: 0,
                entrance: .fade
            )
        )
        return texts
    }

    private func vlogTexts(
        request: TemplateRequest,
        introSeconds: Double,
        outroStart: Double,
        outroSeconds: Double
    ) throws -> [TemplateTextClip] {
        guard let introRange = range(
            start: 0.2,
            duration: introSeconds - 0.2
        ), let outroRange = range(
            start: outroStart + 0.2,
            duration: outroSeconds - 0.2
        ) else {
            throw NarrativeError.invalidTime
        }
        return [
            TemplateTextClip(
                content: request.title,
                destRange: introRange,
                role: .title,
                positionY: -0.14,
                entrance: request.typewriterTitle ? .typewriter : .slideUp
            ),
            TemplateTextClip(
                content: "感谢观看",
                destRange: outroRange,
                role: .outro,
                positionY: 0,
                entrance: .fade
            )
        ]
    }

    // swiftlint:disable:next function_body_length
    private func vlogLayout(
        request: TemplateRequest,
        visuals: [MediaAsset],
        beats: BeatGrid?,
        introSeconds: Double,
        outroSeconds: Double
    ) -> VlogLayout {
        let targetSeconds: Double
        if let targetDuration = request.targetDuration {
            targetSeconds = EditTime.seconds(targetDuration)
        } else {
            // Presets no longer impose a fixed duration: the body is sized from
            // the usable visual material (photos carry their 3s default).
            let materialSeconds = visuals.reduce(0.0) {
                $0 + max(EditTime.seconds($1.duration), 0.05)
            }
            targetSeconds = introSeconds + outroSeconds + materialSeconds
        }
        let bodySeconds = max(0.5, targetSeconds - introSeconds - outroSeconds)
        let boundaries = shotBoundaries(
            seconds: bodySeconds,
            beats: beats,
            pacing: request.pacing
        )
        var clips: [TemplateClip] = []
        if let intro = clip(
            asset: visuals[0],
            start: 0,
            duration: introSeconds,
            motion: .kenBurns
        ) {
            clips.append(intro)
        }
        var cursor = introSeconds
        for (index, span) in boundaries.enumerated() {
            let asset = visuals[(index + 1) % visuals.count]
            if let shot = clip(
                asset: asset,
                start: cursor,
                duration: span,
                motion: motion(for: asset, index: index)
            ) {
                clips.append(shot)
            }
            cursor += span
        }
        if let outro = clip(
            asset: visuals[visuals.count - 1],
            start: cursor,
            duration: outroSeconds,
            motion: .pullOut
        ) {
            clips.append(outro)
        }
        let warnings = visuals.compactMap { asset in
            asset.kind == .image && asset.pixelSize == nil
                ? "照片缺少像素尺寸，可能留黑边：\(asset.displayName)"
                : nil
        }
        return VlogLayout(
            clips: clips,
            outroStart: cursor,
            warnings: warnings
        )
    }

    private func shotBoundaries(
        seconds: Double,
        beats: BeatGrid?,
        pacing: EditPacing
    ) -> [Double] {
        if let beats, !beats.beats.isEmpty {
            let period = EditTime.seconds(beats.beatPeriod)
            let step = period * Double(beatsPerShot(pacing))
            guard step > 0.2 else {
                return [seconds]
            }
            var boundaries: [Double] = []
            var remaining = seconds
            while remaining > 0.45 {
                let take = min(step, remaining)
                boundaries.append(take)
                remaining -= take
            }
            if remaining > 0 {
                if boundaries.isEmpty {
                    boundaries = [seconds]
                } else {
                    boundaries[boundaries.count - 1] += remaining
                }
            }
            return boundaries
        }
        let mean = StructuralEvaluator.durationTargets(
            style: .energetic,
            pacing: pacing
        ).meanSeconds
        let count = max(2, Int((seconds / mean).rounded()))
        let each = seconds / Double(count)
        var boundaries = Array(repeating: each, count: count)
        boundaries[count - 1] = seconds - each * Double(count - 1)
        return boundaries
    }

    private func beatsPerShot(_ pacing: EditPacing) -> Int {
        switch pacing {
        case .fastCut: 1
        case .moderate: 2
        case .slowBurn: 4
        }
    }

    private func clip(
        asset: MediaAsset,
        start: Double,
        duration: Double,
        motion: MotionRecipe
    ) -> TemplateClip? {
        guard duration > 0.05 else { return nil }
        if asset.kind == .video, EditTime.seconds(asset.duration) < duration {
            return nil
        }
        guard let dest = range(start: start, duration: duration),
              let source = sourceRange(asset: asset, duration: duration) else {
            return nil
        }
        return TemplateClip(
            assetID: asset.id,
            sourceRange: source,
            destRange: dest,
            kind: asset.kind == .image ? .image : .video,
            motion: motion,
            muted: true,
            baseScale: fillScale(for: asset)
        )
    }
}
