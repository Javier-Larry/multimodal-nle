import EditTools
import Foundation
import TimelineCore

public enum NarrativeError: Error, Equatable, Sendable {
    case noSpeech
    case emptyPlan
    case invalidTime
    case unknownAsset(String)
    case invalidScene(String)
}

/// One placed clip in a narrative cut. Speech clips keep their embedded audio;
/// B-roll overlays are muted.
public struct NarrativeClip: Codable, Hashable, Sendable {
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let label: String

    public init(
        assetID: AssetID,
        sourceRange: TimeRange,
        destRange: TimeRange,
        label: String
    ) {
        self.assetID = assetID
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.label = label
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case sourceRange = "source_range"
        case destRange = "dest_range"
        case label
    }
}

/// A P2 plan: transcript-driven speech cuts on V1 plus contextual B-roll on V2.
public struct NarrativePlan: Codable, Hashable, Sendable {
    public let title: String
    public let talkAssetID: AssetID
    public let speech: [NarrativeClip]
    public let overlays: [NarrativeClip]
    public let totalDuration: RationalTime
    public let transcriptCoverage: Double
    public let visualRelevance: Double
    public let meanCosine: Double
    public let overlayScores: [Double]

    public init(
        title: String,
        talkAssetID: AssetID,
        speech: [NarrativeClip],
        overlays: [NarrativeClip],
        totalDuration: RationalTime,
        transcriptCoverage: Double,
        visualRelevance: Double,
        meanCosine: Double,
        overlayScores: [Double]
    ) {
        self.title = title
        self.talkAssetID = talkAssetID
        self.speech = speech
        self.overlays = overlays
        self.totalDuration = totalDuration
        self.transcriptCoverage = transcriptCoverage
        self.visualRelevance = visualRelevance
        self.meanCosine = meanCosine
        self.overlayScores = overlayScores
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case talkAssetID = "talk_asset_id"
        case speech
        case overlays
        case totalDuration = "total_duration"
        case transcriptCoverage = "transcript_coverage"
        case visualRelevance = "visual_relevance"
        case meanCosine = "mean_cosine"
        case overlayScores = "overlay_scores"
    }
}
