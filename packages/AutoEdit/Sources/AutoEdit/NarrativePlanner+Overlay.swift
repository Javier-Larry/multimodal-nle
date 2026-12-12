import EditTools
import Foundation
import TimelineCore

struct OverlayResult {
    let clips: [NarrativeClip]
    let scores: [Double]
}

extension NarrativePlanner {
    func overlayClips(
        speech: [NarrativeClip],
        talkAssetID: AssetID,
        catalog: MediaCatalog,
        search: (String) throws -> [SemanticMatch]
    ) throws -> OverlayResult {
        var clips: [NarrativeClip] = []
        var scores: [Double] = []
        var used: Set<String> = []
        for clip in speech {
            let speechSeconds = EditTime.seconds(clip.destRange.duration)
            guard speechSeconds >= minimumOverlaySeconds else { continue }
            let candidates = try search(clip.label).filter {
                $0.assetID != talkAssetID.description
                    && $0.end - $0.start >= minimumOverlaySeconds
            }
            guard let match = candidates.first(where: {
                !used.contains(matchKey($0))
            }) ?? candidates.first else {
                continue
            }
            guard let asset = catalog.assets.first(
                where: { $0.id.description == match.assetID }
            ), let overlay = try overlay(
                for: match,
                speech: clip,
                speechSeconds: speechSeconds,
                asset: asset
            ) else {
                continue
            }
            used.insert(matchKey(match))
            clips.append(overlay)
            scores.append(max(0, match.score))
        }
        return OverlayResult(clips: clips, scores: scores)
    }

    private func overlay(
        for match: SemanticMatch,
        speech: NarrativeClip,
        speechSeconds: Double,
        asset: MediaAsset
    ) throws -> NarrativeClip? {
        let sceneSeconds = min(
            match.end,
            EditTime.seconds(asset.duration)
        ) - match.start
        let wanted = min(
            sceneSeconds,
            min(speechSeconds * 0.65, maximumOverlaySeconds)
        )
        guard wanted >= minimumOverlaySeconds else { return nil }
        let offset = (speechSeconds - wanted) / 2
        let destStartSeconds = EditTime.seconds(speech.destRange.start) + offset
        guard let sourceStart = EditTime.time(seconds: match.start),
              let duration = EditTime.time(seconds: wanted),
              let destStart = EditTime.time(seconds: destStartSeconds) else {
            throw NarrativeError.invalidTime
        }
        let sourceEnd = try adding(sourceStart, duration)
        let destEnd = try adding(destStart, duration)
        let sourceRange = try TimeRange(start: sourceStart, end: sourceEnd)
        let destRange = try TimeRange(start: destStart, end: destEnd)
        return NarrativeClip(
            assetID: asset.id,
            sourceRange: sourceRange,
            destRange: destRange,
            label: speech.label
        )
    }

    private func matchKey(_ match: SemanticMatch) -> String {
        "\(match.assetID)|\(match.sceneIndex)"
    }
}
