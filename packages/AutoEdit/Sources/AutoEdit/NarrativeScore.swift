import EditTools
import Foundation
import TimelineCore

public struct NarrativeScore: Codable, Hashable, Sendable {
    public let technicalPass: Bool
    public let issues: [String]
    public let transcriptCoverage: Double
    public let visualRelevance: Double
    public let speechSeconds: Double
    public let speechShotCount: Int
    public let overlayShotCount: Int

    public init(
        technicalPass: Bool,
        issues: [String],
        transcriptCoverage: Double,
        visualRelevance: Double,
        speechSeconds: Double,
        speechShotCount: Int,
        overlayShotCount: Int
    ) {
        self.technicalPass = technicalPass
        self.issues = issues
        self.transcriptCoverage = transcriptCoverage
        self.visualRelevance = visualRelevance
        self.speechSeconds = speechSeconds
        self.speechShotCount = speechShotCount
        self.overlayShotCount = overlayShotCount
    }

    private enum CodingKeys: String, CodingKey {
        case technicalPass = "technical_pass"
        case issues
        case transcriptCoverage = "transcript_coverage"
        case visualRelevance = "visual_relevance"
        case speechSeconds = "speech_seconds"
        case speechShotCount = "speech_shot_count"
        case overlayShotCount = "overlay_shot_count"
    }
}

public struct NarrativeGates: Codable, Hashable, Sendable {
    public var minimumCoverage: Double
    public var minimumRelevance: Double

    public static let narrative = NarrativeGates(
        minimumCoverage: 0.9,
        minimumRelevance: 0.6
    )

    public init(minimumCoverage: Double = 0.9, minimumRelevance: Double = 0.6) {
        self.minimumCoverage = minimumCoverage
        self.minimumRelevance = minimumRelevance
    }

    public func failures(for score: NarrativeScore) -> [String] {
        var failures: [String] = []
        if !score.technicalPass {
            failures.append(
                "technical: \(score.issues.joined(separator: "; "))"
            )
        }
        if score.transcriptCoverage < minimumCoverage {
            failures.append(
                String(
                    format: "transcript coverage %.2f < %.2f",
                    score.transcriptCoverage,
                    minimumCoverage
                )
            )
        }
        if score.visualRelevance < minimumRelevance {
            failures.append(
                String(
                    format: "visual relevance %.2f < %.2f",
                    score.visualRelevance,
                    minimumRelevance
                )
            )
        }
        return failures
    }

    public func passes(_ score: NarrativeScore) -> Bool {
        failures(for: score).isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case minimumCoverage = "minimum_coverage"
        case minimumRelevance = "minimum_relevance"
    }
}

public enum NarrativeEvaluator {
    public static func evaluate(plan: NarrativePlan) -> NarrativeScore {
        var issues: [String] = []
        if plan.speech.isEmpty {
            issues.append("no speech cuts")
        }
        if plan.totalDuration <= .zero {
            issues.append("timeline has no duration")
        }
        for clip in plan.speech where clip.destRange.duration <= .zero {
            issues.append("zero-length speech clip")
        }
        for clip in plan.overlays where clip.destRange.duration <= .zero {
            issues.append("zero-length overlay clip")
        }
        let speechSeconds = plan.speech.reduce(0.0) {
            $0 + EditTime.seconds($1.destRange.duration)
        }
        return NarrativeScore(
            technicalPass: issues.isEmpty,
            issues: issues,
            transcriptCoverage: plan.transcriptCoverage,
            visualRelevance: plan.visualRelevance,
            speechSeconds: speechSeconds,
            speechShotCount: plan.speech.count,
            overlayShotCount: plan.overlays.count
        )
    }
}
