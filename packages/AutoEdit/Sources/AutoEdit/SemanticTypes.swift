import Foundation
import TimelineCore

public struct SemanticWord: Codable, Hashable, Sendable {
    public let start: Double
    public let end: Double
    public let text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

public struct SemanticTranscriptSegment: Codable, Hashable, Sendable {
    public let start: Double
    public let end: Double
    public let text: String
    public let words: [SemanticWord]

    public init(
        start: Double,
        end: Double,
        text: String,
        words: [SemanticWord]
    ) {
        self.start = start
        self.end = end
        self.text = text
        self.words = words
    }
}

public struct SemanticScene: Codable, Hashable, Sendable {
    public let index: Int
    public let start: Double
    public let end: Double

    public init(index: Int, start: Double, end: Double) {
        self.index = index
        self.start = start
        self.end = end
    }
}

public struct SemanticAnalysis: Codable, Hashable, Sendable {
    public let assetID: String
    public let path: String
    public let duration: Double
    public let transcript: [SemanticTranscriptSegment]
    public let scenes: [SemanticScene]
    public let embeddedScenes: Int
    public let whisperModel: String?
    public let embedModel: String?

    public init(
        assetID: String,
        path: String,
        duration: Double,
        transcript: [SemanticTranscriptSegment],
        scenes: [SemanticScene],
        embeddedScenes: Int,
        whisperModel: String?,
        embedModel: String?
    ) {
        self.assetID = assetID
        self.path = path
        self.duration = duration
        self.transcript = transcript
        self.scenes = scenes
        self.embeddedScenes = embeddedScenes
        self.whisperModel = whisperModel
        self.embedModel = embedModel
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case path
        case duration
        case transcript
        case scenes
        case embeddedScenes = "embedded_scenes"
        case whisperModel = "whisper_model"
        case embedModel = "embed_model"
    }
}

public struct SemanticMatch: Codable, Hashable, Sendable {
    public let assetID: String
    public let sceneIndex: Int
    public let start: Double
    public let end: Double
    public let score: Double

    public init(
        assetID: String,
        sceneIndex: Int,
        start: Double,
        end: Double,
        score: Double
    ) {
        self.assetID = assetID
        self.sceneIndex = sceneIndex
        self.start = start
        self.end = end
        self.score = score
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case sceneIndex = "scene_index"
        case start
        case end
        case score
    }
}

public struct SemanticStatus: Codable, Hashable, Sendable {
    public let version: String
    public let indexedAssets: Int
    public let indexedScenes: Int

    public init(version: String, indexedAssets: Int, indexedScenes: Int) {
        self.version = version
        self.indexedAssets = indexedAssets
        self.indexedScenes = indexedScenes
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case indexedAssets = "indexed_assets"
        case indexedScenes = "indexed_scenes"
    }
}

public struct SpeakerDiarizationSegment: Codable, Hashable, Sendable {
    public let start: Double
    public let end: Double
    public let speaker: Int

    public init(start: Double, end: Double, speaker: Int) {
        self.start = start
        self.end = end
        self.speaker = speaker
    }
}

/// Speaker turns returned by the sidecar's lightweight local diarizer.
public struct SpeakerDiarization: Codable, Hashable, Sendable {
    public let speakers: Int
    public let segments: [SpeakerDiarizationSegment]

    public init(speakers: Int, segments: [SpeakerDiarizationSegment]) {
        self.speakers = speakers
        self.segments = segments
    }
}
