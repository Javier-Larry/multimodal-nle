import EditTools
import Foundation
import TimelineCore
@testable import AutoEdit

struct CatalogFixture {
    let catalog: MediaCatalog
    let musicID: AssetID
    let visualIDs: [AssetID]
}

enum AutoEditFixtures {
    static let frameRate = makeFrameRate()

    static func makeFrameRate() -> RationalTime {
        guard let value = try? RationalTime(num: 30, den: 1) else {
            preconditionFailure("30/1 is a valid frame rate")
        }
        return value
    }

    /// 128 BPM beat grid from time zero, with exact rational beat times.
    static func beats(
        bpm: Double = 128,
        seconds: Double = 20
    ) throws -> BeatGrid {
        let periodSeconds = 60 / bpm
        var beats: [Beat] = []
        var index = 0
        while Double(index) * periodSeconds < seconds {
            guard let time = EditTime.time(
                seconds: Double(index) * periodSeconds,
                denominator: 44_100
            ) else {
                break
            }
            beats.append(Beat(time: time, strength: index % 4 == 0 ? 1 : 0.8))
            index += 1
        }
        guard let period = EditTime.time(
            seconds: periodSeconds,
            denominator: 44_100
        ) else {
            throw BeatAnalyzerError.analysisFailed
        }
        return try BeatGrid(bpm: bpm, beatPeriod: period, beats: beats)
    }

    static func catalog(
        assetCount: Int = 6,
        assetSeconds: Double = 4,
        musicSeconds: Double = 20
    ) throws -> CatalogFixture {
        guard let assetDuration = EditTime.time(seconds: assetSeconds),
              let musicDuration = EditTime.time(seconds: musicSeconds) else {
            throw BeatAnalyzerError.analysisFailed
        }
        let music = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/autocut-music.wav"),
            duration: musicDuration,
            displayName: "music.wav"
        )
        var assets: [MediaAsset] = [music]
        var visualIDs: [AssetID] = []
        for index in 0..<assetCount {
            let asset = MediaAsset(
                url: URL(fileURLWithPath: "/tmp/autocut-shot-\(index).mov"),
                duration: assetDuration,
                displayName: "shot-\(index).mov"
            )
            visualIDs.append(asset.id)
            assets.append(asset)
        }
        return CatalogFixture(
            catalog: try MediaCatalog(assets: assets),
            musicID: music.id,
            visualIDs: visualIDs
        )
    }

    static func brief(
        musicID: AssetID,
        seconds: Double = 15,
        style: EditStyle = .energetic,
        pacing: EditPacing = .fastCut,
        mustInclude: [AssetID] = [],
        maxCandidates: Int = 4,
        seed: UInt64 = 7
    ) throws -> CreativeBrief {
        guard let target = EditTime.time(seconds: seconds, denominator: 1000) else {
            throw BeatAnalyzerError.analysisFailed
        }
        return try CreativeBrief(
            title: "fixture",
            style: style,
            pacing: pacing,
            musicAssetID: musicID,
            targetDuration: target,
            mustInclude: mustInclude,
            maxCandidates: maxCandidates,
            seed: seed
        )
    }
}
