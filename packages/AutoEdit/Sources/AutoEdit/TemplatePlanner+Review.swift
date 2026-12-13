import EditTools
import Foundation
import TimelineCore

struct TemplateReviewContext {
    let request: TemplateRequest
    let visuals: [MediaAsset]
    let search: (String) throws -> [SemanticMatch]
}

private struct ReviewBody {
    var speech: [TemplateClip] = []
    var overlays: [TemplateClip] = []
    var warnings: [String] = []
    var end: Double = 0
}

private struct ReviewIntro {
    let clip: TemplateClip?
    let texts: [TemplateTextClip]
}

extension TemplatePlanner {
    struct ReviewInputs {
        let context: TemplateReviewContext
        let talkID: AssetID
        let cuts: [SpeechSegment]
        let introSeconds: Double
        let outroSeconds: Double
    }

    func reviewPlan(
        request: TemplateRequest,
        analysis: SemanticAnalysis?,
        catalog: MediaCatalog,
        search: @escaping (String) throws -> [SemanticMatch]
    ) throws -> TemplatePlan {
        let inputs = try reviewInputs(
            request: request,
            analysis: analysis,
            catalog: catalog,
            search: search
        )
        var body = try buildBody(
            cuts: inputs.cuts,
            talkID: inputs.talkID,
            context: inputs.context
        )
        let intro = introClips(
            context: inputs.context,
            seconds: inputs.introSeconds
        )
        let outroText = outroTextClip(
            start: body.end,
            seconds: inputs.outroSeconds
        )
        let overlays = assembledOverlays(
            body: body,
            intro: intro,
            context: inputs.context,
            outroSeconds: inputs.outroSeconds
        )
        let total = body.end + inputs.outroSeconds
        guard let totalTime = EditTime.time(seconds: total) else {
            throw NarrativeError.invalidTime
        }
        var texts = intro.texts
        if let outroText {
            texts.append(outroText)
        }
        texts.append(contentsOf: variantTexts(
            request: request,
            body: body
        ))
        body.warnings.append(contentsOf: visualWarnings(
            context: inputs.context
        ))
        return TemplatePlan(
            title: request.title,
            template: request.template,
            speech: body.speech,
            overlays: overlays,
            texts: texts,
            musicAssetID: request.musicAssetID,
            totalDuration: totalTime,
            warnings: body.warnings
        )
    }

    private func reviewInputs(
        request: TemplateRequest,
        analysis: SemanticAnalysis?,
        catalog: MediaCatalog,
        search: @escaping (String) throws -> [SemanticMatch]
    ) throws -> ReviewInputs {
        guard let analysis else {
            throw NarrativeError.noSpeech
        }
        let talkID = AssetID(
            rawValue: UUID(uuidString: analysis.assetID) ?? UUID()
        )
        let visuals = visualAssets(
            catalog: catalog,
            talkID: talkID,
            musicID: request.musicAssetID
        )
        guard !visuals.isEmpty else {
            throw EditPlanError.noUsableAssets
        }
        let introSeconds = 2.4
        let outroSeconds = 2.2
        let bodyTarget = request.targetDuration.map {
            EditTime.seconds($0) - introSeconds - outroSeconds
        }
        let cuts = SpeechCutter.trimmed(
            SpeechCutter.cuts(from: analysis.transcript),
            targetSeconds: bodyTarget,
            minimumSeconds: 0.3
        )
        guard !cuts.isEmpty else {
            throw NarrativeError.noSpeech
        }
        return ReviewInputs(
            context: TemplateReviewContext(
                request: request,
                visuals: visuals,
                search: search
            ),
            talkID: talkID,
            cuts: cuts,
            introSeconds: introSeconds,
            outroSeconds: outroSeconds
        )
    }

    private func variantTexts(
        request: TemplateRequest,
        body: ReviewBody
    ) -> [TemplateTextClip] {
        switch request.template {
        case .tutorial:
            return body.speech.enumerated().compactMap { index, clip in
                guard index % 3 == 0,
                      let range = range(
                          start: EditTime.seconds(clip.destRange.start) + 0.1,
                          duration: 1.3
                      ) else {
                    return nil
                }
                return TemplateTextClip(
                    content: "第 \(index / 3 + 1) 步",
                    destRange: range,
                    role: .chapter,
                    positionY: 0.28,
                    entrance: .slideLeft
                )
            }
        case .interview:
            let host = request.hostName.trimmingCharacters(in: .whitespaces)
            guard !host.isEmpty,
                  let first = body.speech.first,
                  let last = body.speech.last,
                  let range = range(
                      start: EditTime.seconds(first.destRange.start),
                      duration: EditTime.seconds(last.destRange.end)
                          - EditTime.seconds(first.destRange.start)
                  ) else {
                return []
            }
            return [
                TemplateTextClip(
                    content: host,
                    destRange: range,
                    role: .nameCard,
                    positionY: 0.28,
                    entrance: .none
                )
            ]
        case .review, .vlog:
            return []
        }
    }

    private func assembledOverlays(
        body: ReviewBody,
        intro: ReviewIntro,
        context: TemplateReviewContext,
        outroSeconds: Double
    ) -> [TemplateClip] {
        var overlays = body.overlays
        if let clip = intro.clip {
            overlays.append(clip)
        }
        if let outro = clip(
            asset: context.visuals[context.visuals.count - 1],
            start: body.end,
            duration: outroSeconds,
            motion: .pullOut
        ) {
            overlays.append(outro)
        }
        return overlays
    }

    private func buildBody(
        cuts: [SpeechSegment],
        talkID: AssetID,
        context: TemplateReviewContext
    ) throws -> ReviewBody {
        var body = ReviewBody()
        var used: Set<String> = []
        var cursor = 2.4
        for (index, cut) in cuts.enumerated() {
            guard let dest = range(
                start: cursor,
                duration: cut.end - cut.start
            ), let source = range(
                start: cut.start,
                duration: cut.end - cut.start
            ) else {
                throw NarrativeError.invalidTime
            }
            body.speech.append(
                TemplateClip(
                    assetID: talkID,
                    sourceRange: source,
                    destRange: dest,
                    kind: .video,
                    motion: .none,
                    muted: false
                )
            )
            if let overlay = try overlay(
                for: cut,
                at: dest.start,
                index: index,
                context: context,
                used: &used
            ) {
                body.overlays.append(overlay)
            } else if cut.end - cut.start >= 0.8 {
                body.warnings.append("句子没有匹配画面：\(cut.text)")
            }
            cursor += cut.end - cut.start
        }
        body.end = cursor
        return body
    }

    private func overlay(
        for cut: SpeechSegment,
        at start: RationalTime,
        index: Int,
        context: TemplateReviewContext,
        used: inout Set<String>
    ) throws -> TemplateClip? {
        let ids = Set(context.visuals.map(\.id.description))
        let matches = try context.search(cut.text).filter {
            ids.contains($0.assetID) && $0.end - $0.start >= 0.8
        }
        guard let match = matches.first(where: {
            !used.contains("\($0.assetID)|\($0.sceneIndex)")
        }) ?? matches.first,
              let asset = context.visuals.first(
                  where: { $0.id.description == match.assetID }
              ) else {
            return nil
        }
        used.insert("\(match.assetID)|\(match.sceneIndex)")
        let sentence = cut.end - cut.start
        let wanted = min(match.end - match.start, sentence, 6)
        guard wanted >= 0.8,
              let dest = range(start: EditTime.seconds(start), duration: wanted),
              let source = asset.kind == .image
                  ? sourceRange(asset: asset, duration: wanted)
                  : range(start: match.start, duration: wanted) else {
            return nil
        }
        return TemplateClip(
            assetID: asset.id,
            sourceRange: source,
            destRange: dest,
            kind: asset.kind == .image ? .image : .video,
            motion: motion(for: asset, index: index),
            muted: true,
            baseScale: fillScale(for: asset)
        )
    }

    private func introClips(
        context: TemplateReviewContext,
        seconds: Double
    ) -> ReviewIntro {
        let matches = (try? context.search(context.request.title)) ?? []
        let chosen = matches.compactMap { match in
            context.visuals.first { $0.id.description == match.assetID }
        }.first ?? context.visuals[0]
        let clip = clip(
            asset: chosen,
            start: 0,
            duration: seconds,
            motion: chosen.kind == .image ? .kenBurns : .pushIn
        )
        var texts: [TemplateTextClip] = []
        if let titleRange = range(
            start: 0.35,
            duration: seconds - 0.35
        ) {
            texts.append(
                TemplateTextClip(
                    content: context.request.title,
                    destRange: titleRange,
                    role: .title,
                    positionY: -0.18,
                    entrance: context.request.typewriterTitle
                        ? .typewriter
                        : .slideUp
                )
            )
        }
        let host = context.request.hostName
            .trimmingCharacters(in: .whitespaces)
        if context.request.template != .interview,
           !host.isEmpty,
           let nameRange = range(start: 0.6, duration: seconds - 0.6) {
            texts.append(
                TemplateTextClip(
                    content: host,
                    destRange: nameRange,
                    role: .nameCard,
                    positionY: 0.24,
                    entrance: .slideLeft
                )
            )
        }
        return ReviewIntro(clip: clip, texts: texts)
    }

    private func outroTextClip(
        start: Double,
        seconds: Double
    ) -> TemplateTextClip? {
        guard let range = range(start: start + 0.2, duration: seconds - 0.2) else {
            return nil
        }
        return TemplateTextClip(
            content: "感谢观看",
            destRange: range,
            role: .outro,
            positionY: 0,
            entrance: .fade
        )
    }

    private func clip(
        asset: MediaAsset,
        start: Double,
        duration: Double,
        motion: MotionRecipe
    ) -> TemplateClip? {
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

    private func visualWarnings(
        context: TemplateReviewContext
    ) -> [String] {
        context.visuals.compactMap { asset in
            asset.kind == .image && asset.pixelSize == nil
                ? "照片缺少像素尺寸，可能留黑边：\(asset.displayName)"
                : nil
        }
    }
}
