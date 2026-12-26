// swiftlint:disable file_length type_body_length function_body_length function_parameter_count large_tuple
import EditTools
import Foundation
import TimelineCore

/// One viewpoint in a review council. Perspectives are prompts, never tools:
/// a proposal can only contain a plan payload.
public struct CouncilPerspective: Codable, Hashable, Sendable {
    public let id: String
    public let focus: String
    public let instruction: String

    public init(id: String, focus: String, instruction: String) {
        self.id = id
        self.focus = focus
        self.instruction = instruction
    }

    public static let defaults: [CouncilPerspective] = [
        CouncilPerspective(
            id: "rhythm",
            focus: "节奏与音乐结构",
            instruction: "优先让切点落在节拍与音乐段落边界，高能段更密、低能段留白。"
        ),
        CouncilPerspective(
            id: "story",
            focus: "叙事与开场钩子",
            instruction: "优先在开场立刻建立悬念或冲突，镜头顺序服务一个清晰的故事推进。"
        ),
        CouncilPerspective(
            id: "continuity",
            focus: "连续性与素材变化",
            instruction: "避免相邻镜头重复同一素材或跳切，保持视觉变化与空间连贯。"
        )
    ]
}

/// A validated proposal. `selfReportedScore` is recorded for transparency and
/// deliberately ignored by the deterministic judge.
public struct CouncilProposal: Codable, Hashable, Sendable {
    public let perspective: String
    public let plan: LLMPlanPayload
    public let rationale: String
    public let selfReportedScore: Double?

    public init(
        perspective: String,
        plan: LLMPlanPayload,
        rationale: String,
        selfReportedScore: Double?
    ) {
        self.perspective = perspective
        self.plan = plan
        self.rationale = rationale
        self.selfReportedScore = selfReportedScore
    }
}

public struct CouncilPeerReview: Codable, Hashable, Sendable {
    public let reviewer: String
    /// Proposal perspective ids, best first.
    public let ranking: [String]
    public let critique: String

    public init(reviewer: String, ranking: [String], critique: String) {
        self.reviewer = reviewer
        self.ranking = ranking
        self.critique = critique
    }
}

public struct CouncilJudgment: Codable, Hashable, Sendable {
    public let perspective: String
    public let deterministicScore: Double
    public let findingsCount: Int
    public let technicalPass: Bool
    public let selected: Bool

    public init(
        perspective: String,
        deterministicScore: Double,
        findingsCount: Int,
        technicalPass: Bool,
        selected: Bool
    ) {
        self.perspective = perspective
        self.deterministicScore = deterministicScore
        self.findingsCount = findingsCount
        self.technicalPass = technicalPass
        self.selected = selected
    }
}

public struct CouncilReport: Codable, Sendable {
    /// `local`, `llm`, or `fallback` (LLM attempted, no usable proposal).
    public let mode: String
    public let localReviews: [LocalCriticReview]
    public let proposals: [CouncilProposal]
    public let peerReviews: [CouncilPeerReview]
    public let judgments: [CouncilJudgment]
    public let winner: String?
    public let dissent: [String]
    public let divergence: Double
    public let rejectedProposals: Int
    public let fallbackReason: String?
    public let provider: String?
    public let model: String?
    public let usage: AgentUsage
}

/// Context needed to compile and judge council proposals. The proposal itself
/// only carries a structured shot plan; tool calls and timeline edits are not
/// representable.
public struct CouncilProposalContext: Sendable {
    public let task: String
    public let catalog: MediaCatalog
    public let targetDuration: RationalTime
    public let musicAssetID: AssetID?
    public let frameRate: RationalTime
    public let style: EditStyle
    public let pacing: EditPacing
    public let aspectRatio: Double
    public let beats: BeatGrid?
    public let musicStructure: MusicStructure?
    public let blueprint: EditBlueprint?
    public let perspectives: [CouncilPerspective]

    public init(
        task: String,
        catalog: MediaCatalog,
        targetDuration: RationalTime,
        musicAssetID: AssetID? = nil,
        frameRate: RationalTime,
        style: EditStyle = .vlog,
        pacing: EditPacing = .moderate,
        aspectRatio: Double = 16.0 / 9.0,
        beats: BeatGrid? = nil,
        musicStructure: MusicStructure? = nil,
        blueprint: EditBlueprint? = nil,
        perspectives: [CouncilPerspective] = CouncilPerspective.defaults
    ) {
        self.task = task
        self.catalog = catalog
        self.targetDuration = targetDuration
        self.musicAssetID = musicAssetID
        self.frameRate = frameRate
        self.style = style
        self.pacing = pacing
        self.aspectRatio = aspectRatio
        self.beats = beats
        self.musicStructure = musicStructure
        self.blueprint = blueprint
        self.perspectives = perspectives
    }
}

public enum CreativeCouncil {
    /// Default review: deterministic local critics only. This never contacts a
    /// model and never invents a new edit.
    public static func reviewLocal(
        sequence: Sequence,
        context: EditScoreContext
    ) -> CouncilReport {
        let reviews = LocalCritics.review(sequence: sequence, context: context)
        return CouncilReport(
            mode: "local",
            localReviews: reviews,
            proposals: [],
            peerReviews: [],
            judgments: [],
            winner: nil,
            dissent: [],
            divergence: 0,
            rejectedProposals: 0,
            fallbackReason: nil,
            provider: nil,
            model: nil,
            usage: .zero
        )
    }

    /// Runs the LLM council only when explicitly enabled with a configured
    /// provider. Any failure, invalid JSON, or invalid proposal falls back to
    /// deterministic local critics instead of blocking delivery.
    public static func review(
        sequence: Sequence,
        context: EditScoreContext,
        provider: LLMProviderSettings,
        apiKey: String,
        client: AgentClient?,
        proposalContext: CouncilProposalContext?,
        enabled: Bool
    ) -> CouncilReport {
        let send: ((CouncilWireRequest) throws -> CouncilWireResponse)?
        if let client {
            send = { try client.council($0) }
        } else {
            send = nil
        }
        return review(
            sequence: sequence,
            context: context,
            provider: provider,
            apiKey: apiKey,
            proposalContext: proposalContext,
            enabled: enabled,
            send: send
        )
    }

    /// Internal seam used by tests and by `review` above; no behavior differs.
    static func review(
        sequence: Sequence,
        context: EditScoreContext,
        provider: LLMProviderSettings,
        apiKey: String,
        proposalContext: CouncilProposalContext?,
        enabled: Bool,
        send: ((CouncilWireRequest) throws -> CouncilWireResponse)?
    ) -> CouncilReport {
        let local = reviewLocal(sequence: sequence, context: context)
        guard enabled else { return local }
        guard provider.kind != .local else { return local }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider.kind.needsKey, key.isEmpty {
            return fallback(local, reason: "missing API key")
        }
        guard let proposalContext, let send else {
            return fallback(local, reason: "agent sidecar unavailable")
        }
        let request = CouncilWireRequest(
            provider: ProviderWire(
                kind: provider.kind.rawValue,
                model: provider.model,
                apiKey: key,
                baseURL: provider.baseURL.isEmpty ? nil : provider.baseURL,
                includeImages: false
            ),
            task: proposalContext.task,
            media: proposalContext.catalog.assets.map {
                CouncilMediaWire(
                    assetID: $0.id.description,
                    durationSeconds: EditTime.seconds($0.duration),
                    label: $0.displayName
                )
            },
            targetDurationSeconds: EditTime.seconds(proposalContext.targetDuration),
            musicAssetID: proposalContext.musicAssetID?.description,
            perspectives: proposalContext.perspectives.map {
                CouncilPerspectiveWire(
                    id: $0.id,
                    focus: $0.focus,
                    instruction: $0.instruction
                )
            }
        )
        let wire: CouncilWireResponse
        do {
            wire = try send(request)
        } catch {
            let message = (error as? AgentClientError)?.message ?? "\(error)"
            return fallback(local, reason: "council failed: \(message)")
        }
        return judge(
            wire: wire,
            local: local,
            context: context,
            proposalContext: proposalContext,
            provider: provider
        )
    }

    // MARK: - Deterministic judge

    private static func judge(
        wire: CouncilWireResponse,
        local: CouncilReport,
        context: EditScoreContext,
        proposalContext: CouncilProposalContext,
        provider: LLMProviderSettings
    ) -> CouncilReport {
        let validPerspectives = Set(proposalContext.perspectives.map(\.id))
        var proposals: [CouncilProposal] = []
        var rejected = wire.rejectedProposals
        for item in wire.proposals {
            guard validPerspectives.contains(item.perspective) else {
                rejected += 1
                continue
            }
            if let score = item.selfScore, !score.isFinite {
                rejected += 1
                continue
            }
            proposals.append(
                CouncilProposal(
                    perspective: item.perspective,
                    plan: item.plan,
                    rationale: item.rationale,
                    selfReportedScore: item.selfScore
                )
            )
        }
        guard !proposals.isEmpty else {
            return fallback(
                local,
                reason: "no valid council proposals",
                rejected: rejected,
                provider: provider,
                usage: wire.usage
            )
        }
        let proposalIDs = proposals.map(\.perspective)
        let peerReviews = wire.peerReviews.compactMap { review -> CouncilPeerReview? in
            guard proposalIDs.contains(review.reviewer),
                  !review.ranking.isEmpty,
                  Set(review.ranking).isSubset(of: Set(proposalIDs)) else {
                return nil
            }
            return CouncilPeerReview(
                reviewer: review.reviewer,
                ranking: review.ranking,
                critique: review.critique
            )
        }
        var judged: [(proposal: CouncilProposal, score: Double, findings: Int, pass: Bool)] = []
        for proposal in proposals {
            guard let result = try? judgeProposal(
                proposal,
                context: context,
                proposalContext: proposalContext
            ) else {
                rejected += 1
                continue
            }
            judged.append((proposal, result.score, result.findings, result.pass))
        }
        guard !judged.isEmpty else {
            return fallback(
                local,
                reason: "council proposals failed validation",
                rejected: rejected,
                provider: provider,
                usage: wire.usage
            )
        }
        let winner = judged.max { left, right in
            if left.score == right.score {
                return left.proposal.perspective > right.proposal.perspective
            }
            return left.score < right.score
        }?.proposal.perspective
        let judgments = judged.map { entry in
            CouncilJudgment(
                perspective: entry.proposal.perspective,
                deterministicScore: entry.score,
                findingsCount: entry.findings,
                technicalPass: entry.pass,
                selected: entry.proposal.perspective == winner
            )
        }
        let dissent = peerReviews
            .filter { $0.ranking.first != winner }
            .map(\.reviewer)
        let divergence = divergenceRate(peerReviews)
        return CouncilReport(
            mode: "llm",
            localReviews: local.localReviews,
            proposals: judged.map(\.proposal),
            peerReviews: peerReviews,
            judgments: judgments,
            winner: winner,
            dissent: dissent,
            divergence: divergence,
            rejectedProposals: rejected,
            fallbackReason: nil,
            provider: provider.kind.rawValue,
            model: provider.model,
            usage: wire.usage
        )
    }

    private static func judgeProposal(
        _ proposal: CouncilProposal,
        context: EditScoreContext,
        proposalContext: CouncilProposalContext
    ) throws -> (score: Double, findings: Int, pass: Bool) {
        let result = LLMPlanResult(
            plan: proposal.plan,
            provider: "council",
            model: proposal.perspective,
            storyboardFrames: 0
        )
        let plan = try LLMPlanCompiler.compile(
            result,
            targetDuration: proposalContext.targetDuration,
            catalog: proposalContext.catalog,
            frameRate: proposalContext.frameRate
        )
        let compiled = try EditPlanCompiler.compile(
            plan: plan,
            catalog: proposalContext.catalog,
            frameRate: proposalContext.frameRate
        )
        let evaluationContext = EditScoreContext(
            style: context.style,
            pacing: context.pacing,
            frameRate: context.frameRate,
            beats: context.beats,
            aspectRatio: context.aspectRatio,
            musicStructure: context.musicStructure,
            blueprint: context.blueprint
        )
        let score = StructuralEvaluator.evaluate(
            sequence: compiled.sequence,
            context: evaluationContext
        )
        let findings = StructuralEvaluator.findings(
            sequence: compiled.sequence,
            aspectRatio: context.aspectRatio,
            frameRate: context.frameRate,
            blueprint: context.blueprint
        )
        // Self-reported scores and peer rankings never enter this number.
        guard score.technicalPass else {
            return (0, findings.count, false)
        }
        let alignment = score.beatAlignment ?? score.pacingFit
        var total = 0.55 * alignment + 0.25 * score.pacingFit
        var weight = 0.8
        if let fit = score.blueprintFit {
            total += 0.12 * fit
            weight += 0.12
        }
        if let section = score.musicSectionAlignment,
           let energy = score.energyDensityFit {
            total += 0.08 * (0.5 * section + 0.5 * energy)
            weight += 0.08
        }
        let base = weight > 0 ? total / weight : 0
        let penalized = max(0, base - 0.03 * Double(findings.count))
        return (penalized, findings.count, true)
    }

    private static func divergenceRate(_ reviews: [CouncilPeerReview]) -> Double {
        guard reviews.count > 1 else { return 0 }
        var pairs = 0
        var disagree = 0
        for left in 0..<reviews.count {
            for right in (left + 1)..<reviews.count {
                pairs += 1
                if reviews[left].ranking.first != reviews[right].ranking.first {
                    disagree += 1
                }
            }
        }
        return pairs > 0 ? Double(disagree) / Double(pairs) : 0
    }

    private static func fallback(
        _ local: CouncilReport,
        reason: String,
        rejected: Int = 0,
        provider: LLMProviderSettings? = nil,
        usage: AgentUsage = .zero
    ) -> CouncilReport {
        CouncilReport(
            mode: "fallback",
            localReviews: local.localReviews,
            proposals: [],
            peerReviews: [],
            judgments: [],
            winner: nil,
            dissent: [],
            divergence: 0,
            rejectedProposals: rejected,
            fallbackReason: reason,
            provider: provider?.kind.rawValue,
            model: provider?.model,
            usage: usage
        )
    }
}

// MARK: - Agent sidecar wire types

struct CouncilMediaWire: Encodable {
    let assetID: String
    let durationSeconds: Double
    let label: String?

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case durationSeconds = "duration_seconds"
        case label
    }
}

struct CouncilPerspectiveWire: Encodable {
    let id: String
    let focus: String
    let instruction: String
}

struct CouncilWireRequest: Encodable {
    let method = "council"
    let provider: ProviderWire
    let task: String
    let media: [CouncilMediaWire]
    let targetDurationSeconds: Double
    let musicAssetID: String?
    let perspectives: [CouncilPerspectiveWire]

    private enum CodingKeys: String, CodingKey {
        case method
        case provider
        case task
        case media
        case targetDurationSeconds = "target_duration_seconds"
        case musicAssetID = "music_asset_id"
        case perspectives
    }
}

struct CouncilWireProposal: Decodable {
    let perspective: String
    let plan: LLMPlanPayload
    let rationale: String
    let selfScore: Double?

    private enum CodingKeys: String, CodingKey {
        case perspective
        case plan
        case rationale
        case selfScore = "self_score"
    }
}

struct CouncilWirePeerReview: Decodable {
    let reviewer: String
    let ranking: [String]
    let critique: String
}

struct CouncilWireResponse: Decodable {
    let proposals: [CouncilWireProposal]
    let peerReviews: [CouncilWirePeerReview]
    let rejectedProposals: Int
    let usage: AgentUsage

    private enum CodingKeys: String, CodingKey {
        case proposals
        case peerReviews = "peer_reviews"
        case rejectedProposals = "rejected_proposals"
        case usage
    }
}

// swiftlint:enable file_length type_body_length function_body_length function_parameter_count large_tuple
