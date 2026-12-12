import EditTools
import Foundation
import TimelineCore

public enum AutoCutError: Error, Equatable, Sendable {
    case noCandidates
    case invalidConfiguration
}

public struct EditRefinement: Codable, Hashable, Sendable {
    public let step: Int
    public let description: String
    public let rankBefore: Double
    public let rankAfter: Double

    public init(
        step: Int,
        description: String,
        rankBefore: Double,
        rankAfter: Double
    ) {
        self.step = step
        self.description = description
        self.rankBefore = rankBefore
        self.rankAfter = rankAfter
    }
}

public struct AutoCutConfiguration: Sendable {
    public var gates: EditScoreGates
    public var maxRefinementSteps: Int
    public var minimumImprovement: Double
    public var beatWeight: Double
    public var pacingWeight: Double

    public init(
        gates: EditScoreGates = .beatMontage,
        maxRefinementSteps: Int = 6,
        minimumImprovement: Double = 0.005,
        beatWeight: Double = 0.65,
        pacingWeight: Double = 0.35
    ) {
        self.gates = gates
        self.maxRefinementSteps = maxRefinementSteps
        self.minimumImprovement = minimumImprovement
        self.beatWeight = beatWeight
        self.pacingWeight = pacingWeight
    }
}

public struct EditCandidate: Sendable {
    public let plan: EditPlan
    public let score: EditScore
    public let rank: Double
    public let compiled: CompiledEdit

    public init(
        plan: EditPlan,
        score: EditScore,
        rank: Double,
        compiled: CompiledEdit
    ) {
        self.plan = plan
        self.score = score
        self.rank = rank
        self.compiled = compiled
    }
}

public struct AutoCutOutcome: Sendable {
    public let winner: EditCandidate
    public let candidates: [EditCandidate]
    public let refinements: [EditRefinement]
    public let gateFailures: [String]

    public var passedGates: Bool {
        gateFailures.isEmpty
    }
}

/// Candidate generation → deterministic scoring → greedy local refinement.
///
/// The loop never renders while searching: scoring reads only the timeline and
/// the beat grid. A full render happens once, for the winner, at delivery time.
public struct AutoCutLoop: Sendable {
    let catalog: MediaCatalog
    let brief: CreativeBrief
    let beats: BeatGrid
    let frameRate: RationalTime
    let configuration: AutoCutConfiguration

    public init(
        catalog: MediaCatalog,
        brief: CreativeBrief,
        beats: BeatGrid,
        frameRate: RationalTime,
        configuration: AutoCutConfiguration = AutoCutConfiguration()
    ) {
        self.catalog = catalog
        self.brief = brief
        self.beats = beats
        self.frameRate = frameRate
        self.configuration = configuration
    }

    public func run() throws -> AutoCutOutcome {
        let plans = try BeatMontagePlanner().candidates(
            brief: brief,
            beats: beats,
            catalog: catalog
        )
        var evaluated: [EditCandidate] = []
        for plan in plans {
            let compiled = try EditPlanCompiler.compile(
                plan: plan,
                catalog: catalog,
                frameRate: frameRate
            )
            evaluated.append(candidate(plan: plan, compiled: compiled))
        }
        guard var best = evaluated.max(by: { $0.rank < $1.rank }) else {
            throw AutoCutError.noCandidates
        }

        var refinements: [EditRefinement] = []
        let steps = max(0, configuration.maxRefinementSteps)
        for step in 1...max(1, steps) where steps > 0 {
            guard let improvement = refineOnce(from: best) else { break }
            guard improvement.candidate.rank - best.rank > configuration.minimumImprovement else {
                break
            }
            refinements.append(
                EditRefinement(
                    step: step,
                    description: improvement.description,
                    rankBefore: best.rank,
                    rankAfter: improvement.candidate.rank
                )
            )
            best = improvement.candidate
        }

        return AutoCutOutcome(
            winner: best,
            candidates: evaluated,
            refinements: refinements,
            gateFailures: configuration.gates.failures(for: best.score)
        )
    }

    // MARK: - Scoring

    func rank(of score: EditScore) -> Double {
        guard score.technicalPass else { return 0 }
        let alignment = score.beatAlignment ?? 0
        return configuration.beatWeight * alignment
            + configuration.pacingWeight * score.pacingFit
    }

    func candidate(plan: EditPlan, compiled: CompiledEdit) -> EditCandidate {
        let score = StructuralEvaluator.evaluate(
            sequence: compiled.sequence,
            context: EditScoreContext(
                style: brief.style,
                pacing: brief.pacing,
                frameRate: frameRate,
                beats: beats
            )
        )
        return EditCandidate(
            plan: plan,
            score: score,
            rank: rank(of: score),
            compiled: compiled
        )
    }
}
