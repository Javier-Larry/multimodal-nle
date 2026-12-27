import EditTools
import Foundation
import TimelineCore

public enum AutoCutError: Error, Equatable, Sendable {
    case noCandidates
    case invalidConfiguration
}

/// Why the bounded refinement search ended. `gatesSatisfied` is used only by
/// the opt-in early stop; with the default policy a run can stop at
/// `.noImprovement` or `.refinementLimit` while still passing its gates.
/// Use `AutoCutOutcome.passedGates` for the acceptance verdict, not this value.
public enum AutoCutStopReason: String, Codable, Hashable, Sendable {
    case gatesSatisfied
    case noImprovement
    case refinementLimit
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
    /// Extra ranking weight used only when a music structure was analyzed.
    public var musicWeight: Double
    /// Extra ranking weight used only when a blueprint was supplied.
    public var blueprintWeight: Double
    /// Stop as soon as the structural gates pass. The default stays `false`
    /// because passing the minimum gates is not the same as exhausting the
    /// quality-affecting local moves (pacing can still improve beyond 0.55).
    public var stopWhenGatesPass: Bool

    public init(
        gates: EditScoreGates = .beatMontage,
        maxRefinementSteps: Int = 6,
        minimumImprovement: Double = 0.005,
        beatWeight: Double = 0.65,
        pacingWeight: Double = 0.35,
        musicWeight: Double = 0.2,
        blueprintWeight: Double = 0.1,
        stopWhenGatesPass: Bool = false
    ) {
        self.gates = gates
        self.maxRefinementSteps = maxRefinementSteps
        self.minimumImprovement = minimumImprovement
        self.beatWeight = beatWeight
        self.pacingWeight = pacingWeight
        self.musicWeight = musicWeight
        self.blueprintWeight = blueprintWeight
        self.stopWhenGatesPass = stopWhenGatesPass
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
    public let stopReason: AutoCutStopReason

    public var passedGates: Bool {
        gateFailures.isEmpty
    }
}

private struct AutoCutRefinementResult {
    let best: EditCandidate
    let refinements: [EditRefinement]
    let stopReason: AutoCutStopReason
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
    let musicStructure: MusicStructure?
    let blueprint: EditBlueprint?

    public init(
        catalog: MediaCatalog,
        brief: CreativeBrief,
        beats: BeatGrid,
        frameRate: RationalTime,
        configuration: AutoCutConfiguration = AutoCutConfiguration(),
        musicStructure: MusicStructure? = nil,
        blueprint: EditBlueprint? = nil
    ) {
        self.catalog = catalog
        self.brief = brief
        self.beats = beats
        self.frameRate = frameRate
        self.configuration = configuration
        self.musicStructure = musicStructure
        self.blueprint = blueprint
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
        guard let initial = evaluated.max(by: { $0.rank < $1.rank }) else {
            throw AutoCutError.noCandidates
        }

        let refined = refine(from: initial)
        let best = refined.best

        return AutoCutOutcome(
            winner: best,
            candidates: evaluated,
            refinements: refined.refinements,
            gateFailures: configuration.gates.failures(for: best.score),
            stopReason: refined.stopReason
        )
    }

    /// Run the bounded greedy pass. A move that is not strictly better than
    /// the current candidate is dropped, so `best` can only move forward.
    private func refine(
        from initial: EditCandidate
    ) -> AutoCutRefinementResult {
        var best = initial
        var refinements: [EditRefinement] = []
        let steps = max(0, configuration.maxRefinementSteps)
        var stopReason: AutoCutStopReason = .refinementLimit
        if configuration.stopWhenGatesPass,
           configuration.gates.failures(for: best.score).isEmpty {
            stopReason = .gatesSatisfied
        } else if steps > 0 {
            for step in 1...steps {
                guard let improvement = refineOnce(from: best) else {
                    stopReason = .noImprovement
                    break
                }
                guard improvement.candidate.rank - best.rank
                    > configuration.minimumImprovement else {
                    stopReason = .noImprovement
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
                if configuration.stopWhenGatesPass,
                   configuration.gates.failures(for: best.score).isEmpty {
                    stopReason = .gatesSatisfied
                    break
                }
            }
        }
        return AutoCutRefinementResult(
            best: best,
            refinements: refinements,
            stopReason: stopReason
        )
    }

    // MARK: - Scoring

    func rank(of score: EditScore) -> Double {
        guard score.technicalPass else { return 0 }
        let alignment = score.beatAlignment ?? 0
        var total = configuration.beatWeight * alignment
            + configuration.pacingWeight * score.pacingFit
        var weight = configuration.beatWeight + configuration.pacingWeight
        if let structure = score.musicSectionAlignment,
           let energy = score.energyDensityFit {
            total += configuration.musicWeight * (0.5 * structure + 0.5 * energy)
            weight += configuration.musicWeight
        }
        if let fit = score.blueprintFit {
            total += configuration.blueprintWeight * fit
            weight += configuration.blueprintWeight
        }
        return weight > 0 ? total / weight : 0
    }

    func candidate(plan: EditPlan, compiled: CompiledEdit) -> EditCandidate {
        let score = StructuralEvaluator.evaluate(
            sequence: compiled.sequence,
            context: EditScoreContext(
                style: brief.style,
                pacing: brief.pacing,
                frameRate: frameRate,
                beats: beats,
                musicStructure: musicStructure,
                blueprint: blueprint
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
