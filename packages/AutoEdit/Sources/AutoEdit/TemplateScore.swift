import EditTools
import Foundation
import TimelineCore

public struct TemplateScore: Codable, Hashable, Sendable {
    public let technicalPass: Bool
    public let issues: [String]
    public let speechSegments: Int
    public let coveredSegments: Int
    public let transcriptCoverage: Double
    public let hasIntro: Bool
    public let hasOutro: Bool
    public let overlayCount: Int
    public let totalDuration: RationalTime
    public let blueprintFit: Double?
    public let blueprintFindings: [EditFinding]?
    public let musicSectionAlignment: Double?
    public let energyDensityFit: Double?

    public init(
        technicalPass: Bool,
        issues: [String],
        speechSegments: Int,
        coveredSegments: Int,
        transcriptCoverage: Double,
        hasIntro: Bool,
        hasOutro: Bool,
        overlayCount: Int,
        totalDuration: RationalTime,
        blueprintFit: Double? = nil,
        blueprintFindings: [EditFinding]? = nil,
        musicSectionAlignment: Double? = nil,
        energyDensityFit: Double? = nil
    ) {
        self.technicalPass = technicalPass
        self.issues = issues
        self.speechSegments = speechSegments
        self.coveredSegments = coveredSegments
        self.transcriptCoverage = transcriptCoverage
        self.hasIntro = hasIntro
        self.hasOutro = hasOutro
        self.overlayCount = overlayCount
        self.totalDuration = totalDuration
        self.blueprintFit = blueprintFit
        self.blueprintFindings = blueprintFindings
        self.musicSectionAlignment = musicSectionAlignment
        self.energyDensityFit = energyDensityFit
    }

    private enum CodingKeys: String, CodingKey {
        case technicalPass = "technical_pass"
        case issues
        case speechSegments = "speech_segments"
        case coveredSegments = "covered_segments"
        case transcriptCoverage = "transcript_coverage"
        case hasIntro = "has_intro"
        case hasOutro = "has_outro"
        case overlayCount = "overlay_count"
        case totalDuration = "total_duration"
        case blueprintFit = "blueprint_fit"
        case blueprintFindings = "blueprint_findings"
        case musicSectionAlignment = "music_section_alignment"
        case energyDensityFit = "energy_density_fit"
    }
}

public struct TemplateGates: Codable, Hashable, Sendable {
    public var minimumCoverage: Double
    public var requireIntro: Bool
    public var requireOutro: Bool

    public static let standard = TemplateGates(
        minimumCoverage: 0.8,
        requireIntro: true,
        requireOutro: true
    )

    public init(
        minimumCoverage: Double = 0.8,
        requireIntro: Bool = true,
        requireOutro: Bool = true
    ) {
        self.minimumCoverage = minimumCoverage
        self.requireIntro = requireIntro
        self.requireOutro = requireOutro
    }

    public func failures(for score: TemplateScore) -> [String] {
        var failures: [String] = []
        if !score.technicalPass {
            failures.append(
                "technical: \(score.issues.joined(separator: "; "))"
            )
        }
        if score.transcriptCoverage < minimumCoverage {
            failures.append(
                String(
                    format: "画面覆盖 %.2f < %.2f",
                    score.transcriptCoverage,
                    minimumCoverage
                )
            )
        }
        if requireIntro, !score.hasIntro {
            failures.append("缺少片头")
        }
        if requireOutro, !score.hasOutro {
            failures.append("缺少片尾")
        }
        return failures
    }

    public func passes(_ score: TemplateScore) -> Bool {
        failures(for: score).isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case minimumCoverage = "minimum_coverage"
        case requireIntro = "require_intro"
        case requireOutro = "require_outro"
    }
}

public enum TemplateEvaluator {
    // swiftlint:disable:next function_body_length
    public static func evaluate(plan: TemplatePlan) -> TemplateScore {
        var issues: [String] = []
        if plan.speech.isEmpty {
            issues.append("no speech or visual shots")
        }
        if plan.totalDuration <= .zero {
            issues.append("timeline has no duration")
        }
        let eligible = plan.speech.filter {
            EditTime.seconds($0.destRange.duration) >= 0.8
        }
        let overlayStarts = Set(plan.overlays.map {
            EditTime.seconds($0.destRange.start)
        })
        let covered = eligible.filter { clip in
            overlayStarts.contains { abs($0 - EditTime.seconds(clip.destRange.start)) <= 0.05 }
        }.count
        let coverage = plan.template == .vlog
            || plan.template == .promo
            || eligible.isEmpty
            ? 1
            : Double(covered) / Double(eligible.count)
        let hasIntro = plan.texts.contains { $0.role == .title }
        let hasOutro = plan.texts.contains { $0.role == .outro }
        let blueprint = BlueprintLibrary.templateConformance(plan: plan)
        let primary = (plan.speech.isEmpty ? plan.overlays : plan.speech)
            .sorted { $0.destRange.start < $1.destRange.start }
        let musicAlignment = plan.musicStructure.flatMap { structure in
            StructuralEvaluator.musicSectionAlignment(
                cuts: primary.dropFirst().map {
                    EditTime.seconds($0.destRange.start)
                },
                structure: structure
            )
        }
        let energyFit = plan.musicStructure.flatMap { structure in
            StructuralEvaluator.energyDensityFit(
                spans: primary.map {
                    (
                        start: EditTime.seconds($0.destRange.start),
                        duration: EditTime.seconds($0.destRange.duration)
                    )
                },
                structure: structure
            )
        }
        return TemplateScore(
            technicalPass: issues.isEmpty,
            issues: issues,
            speechSegments: eligible.count,
            coveredSegments: covered,
            transcriptCoverage: coverage,
            hasIntro: hasIntro,
            hasOutro: hasOutro,
            overlayCount: plan.overlays.count,
            totalDuration: plan.totalDuration,
            blueprintFit: blueprint.fit,
            blueprintFindings: blueprint.findings,
            musicSectionAlignment: musicAlignment,
            energyDensityFit: energyFit
        )
    }
}
