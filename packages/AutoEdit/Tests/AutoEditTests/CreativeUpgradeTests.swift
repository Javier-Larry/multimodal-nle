// swiftlint:disable file_length function_body_length
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

private enum UpgradeFixtureError: Error {
    case invalidTime
}

private func upgradeTime(_ seconds: Double) throws -> RationalTime {
    guard let time = EditTime.time(seconds: seconds, denominator: 1000) else {
        throw UpgradeFixtureError.invalidTime
    }
    return time
}

private func upgradeMusicStructure() throws -> MusicStructure {
    let sections = [
        try MusicSection(
            label: .intro,
            start: .zero,
            end: try upgradeTime(2),
            energy: 0.2,
            confidence: 0.8
        ),
        try MusicSection(
            label: .build,
            start: try upgradeTime(2),
            end: try upgradeTime(8),
            energy: 0.5,
            confidence: 0.8
        ),
        try MusicSection(
            label: .peak,
            start: try upgradeTime(8),
            end: try upgradeTime(16),
            energy: 0.9,
            confidence: 0.8
        ),
        try MusicSection(
            label: .outro,
            start: try upgradeTime(16),
            end: try upgradeTime(20),
            energy: 0.3,
            confidence: 0.8
        )
    ]
    return try MusicStructure(
        bpm: 128,
        beatPeriod: try upgradeTime(60.0 / 128.0),
        beatsPerBar: 4,
        duration: try upgradeTime(20),
        sections: sections,
        phraseBoundaries: try [4, 8, 12, 16].map(upgradeTime),
        confidence: 0.75
    )
}

private func upgradeBlueprint(
    name: String = "council-check",
    template: String = "test",
    slots: [BlueprintSlot],
    distinct: Bool = true,
    allowExtraShots: Bool = false
) throws -> EditBlueprint {
    try EditBlueprint(
        name: name,
        template: template,
        targetDurationSeconds: 4,
        durationToleranceSeconds: 0.15,
        slots: slots,
        requireDistinctAdjacentAssets: distinct,
        allowExtraShots: allowExtraShots
    )
}

private struct CouncilFixture {
    let catalog: MediaCatalog
    let assets: [MediaAsset]
    let musicID: AssetID
    let beats: BeatGrid
    let sequence: Sequence
    let context: EditScoreContext
    let proposalContext: CouncilProposalContext
    let firstAssetID: String
    let secondAssetID: String

    func payload(title: String, firstSeconds: Double, secondSeconds: Double) -> LLMPlanPayload {
        LLMPlanPayload(
            title: title,
            shots: [
                LLMPlanShot(
                    assetID: firstAssetID,
                    sourceInSeconds: 0,
                    durationSeconds: firstSeconds
                ),
                LLMPlanShot(
                    assetID: secondAssetID,
                    sourceInSeconds: 0,
                    durationSeconds: secondSeconds
                )
            ],
            musicAssetID: musicID.description
        )
    }
}

private func makeCouncilFixture() throws -> CouncilFixture {
    let fixture = try AutoEditFixtures.catalog(
        assetCount: 4,
        assetSeconds: 4,
        musicSeconds: 20
    )
    let assets = fixture.visualIDs.compactMap {
        fixture.catalog.asset($0)
    }
    guard assets.count >= 2 else {
        throw UpgradeFixtureError.invalidTime
    }
    let beats = try AutoEditFixtures.beats()
    let frameRate = AutoEditFixtures.frameRate
    let structure = try upgradeMusicStructure()
    let slots = [
        try BlueprintSlot(
            id: "hook",
            role: "hook",
            minimumSeconds: 0.9,
            maximumSeconds: 1.1,
            anchor: .opening
        ),
        try BlueprintSlot(
            id: "payoff",
            role: "payoff",
            minimumSeconds: 2.9,
            maximumSeconds: 3.1,
            anchor: .closing
        )
    ]
    let blueprint = try upgradeBlueprint(slots: slots)
    let target = try upgradeTime(4)
    let sequence = try makeAgentProject().project.sequences[0]
    let context = EditScoreContext(
        style: .vlog,
        pacing: .moderate,
        frameRate: frameRate,
        beats: beats,
        musicStructure: structure,
        blueprint: blueprint
    )
    let proposalContext = CouncilProposalContext(
        task: "城市夜跑",
        catalog: fixture.catalog,
        targetDuration: target,
        musicAssetID: fixture.musicID,
        frameRate: frameRate,
        style: .vlog,
        pacing: .moderate,
        beats: beats,
        musicStructure: structure,
        blueprint: blueprint
    )
    return CouncilFixture(
        catalog: fixture.catalog,
        assets: assets,
        musicID: fixture.musicID,
        beats: beats,
        sequence: sequence,
        context: context,
        proposalContext: proposalContext,
        firstAssetID: assets[0].id.description,
        secondAssetID: assets[1].id.description
    )
}

private func councilWire(
    rhythmSelfScore: Double,
    storySelfScore: Double,
    fixture: CouncilFixture
) -> CouncilWireResponse {
    let weak = fixture.payload(
        title: "weak",
        firstSeconds: 2,
        secondSeconds: 2
    )
    let strong = fixture.payload(
        title: "strong",
        firstSeconds: 1,
        secondSeconds: 3
    )
    let invalid = LLMPlanPayload(
        title: "invalid",
        shots: [
            LLMPlanShot(
                assetID: "missing-asset",
                sourceInSeconds: 0,
                durationSeconds: 4
            )
        ],
        musicAssetID: nil
    )
    return CouncilWireResponse(
        proposals: [
            CouncilWireProposal(
                perspective: "rhythm",
                plan: weak,
                rationale: "fills the beat",
                selfScore: rhythmSelfScore
            ),
            CouncilWireProposal(
                perspective: "story",
                plan: strong,
                rationale: "opens short",
                selfScore: storySelfScore
            ),
            CouncilWireProposal(
                perspective: "ghost",
                plan: strong,
                rationale: "unknown viewpoint",
                selfScore: 1
            ),
            CouncilWireProposal(
                perspective: "continuity",
                plan: invalid,
                rationale: "unknown asset",
                selfScore: 1
            )
        ],
        peerReviews: [
            CouncilWirePeerReview(
                reviewer: "rhythm",
                ranking: ["story", "rhythm"],
                critique: "story flows better"
            ),
            CouncilWirePeerReview(
                reviewer: "story",
                ranking: ["rhythm", "story"],
                critique: "rhythm follows the beat"
            ),
            CouncilWirePeerReview(
                reviewer: "ghost",
                ranking: ["story"],
                critique: "invalid reviewer"
            )
        ],
        rejectedProposals: 1,
        usage: AgentUsage(promptTokens: 10, completionTokens: 4, totalTokens: 14)
    )
}

@Suite("Creative council")
struct CreativeCouncilTests {
    @Test("local review is deterministic and needs no model")
    func localReview() throws {
        let fixture = try makeCouncilFixture()
        let first = CreativeCouncil.reviewLocal(
            sequence: fixture.sequence,
            context: fixture.context
        )
        let second = CreativeCouncil.reviewLocal(
            sequence: fixture.sequence,
            context: fixture.context
        )
        #expect(first.mode == "local")
        #expect(first.localReviews.count == 3)
        #expect(first.proposals.isEmpty)
        #expect(first.winner == nil)
        #expect(first.usage.totalTokens == 0)
        #expect(first.localReviews == second.localReviews)

        var calls = 0
        let disabled = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: LLMProviderSettings(kind: .deepseek, model: "deepseek-chat"),
            apiKey: "sk-test",
            proposalContext: fixture.proposalContext,
            enabled: false,
            send: { _ in
                calls += 1
                return councilWire(
                    rhythmSelfScore: 1,
                    storySelfScore: 0,
                    fixture: fixture
                )
            }
        )
        #expect(disabled.mode == "local")
        #expect(calls == 0)

        let localProvider = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: LLMProviderSettings(kind: .local),
            apiKey: "",
            proposalContext: fixture.proposalContext,
            enabled: true,
            send: { _ in
                calls += 1
                return councilWire(
                    rhythmSelfScore: 1,
                    storySelfScore: 0,
                    fixture: fixture
                )
            }
        )
        #expect(localProvider.mode == "local")
        #expect(calls == 0)
    }

    @Test("judge ignores self scores, filters invalid proposals, and keeps dissent")
    func deterministicJudge() throws {
        let fixture = try makeCouncilFixture()
        var requestCount = 0
        let report = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: LLMProviderSettings(kind: .deepseek, model: "deepseek-chat"),
            apiKey: "sk-test",
            proposalContext: fixture.proposalContext,
            enabled: true,
            send: { request in
                requestCount += 1
                #expect(request.task == "城市夜跑")
                #expect(request.perspectives.count == 3)
                #expect(request.media.count == fixture.catalog.assets.count)
                return councilWire(
                    rhythmSelfScore: 100,
                    storySelfScore: 0,
                    fixture: fixture
                )
            }
        )
        #expect(requestCount == 1)
        #expect(report.mode == "llm")
        #expect(report.winner == "story")
        #expect(report.provider == "deepseek")
        #expect(report.model == "deepseek-chat")
        #expect(report.usage.totalTokens == 14)
        #expect(report.localReviews.count == 3)
        #expect(report.proposals.count == 2)
        #expect(report.rejectedProposals == 3)
        #expect(report.peerReviews.count == 2)
        #expect(report.dissent == ["story"])
        #expect(report.divergence == 1)
        let rhythm = try #require(
            report.proposals.first { $0.perspective == "rhythm" }
        )
        let story = try #require(
            report.proposals.first { $0.perspective == "story" }
        )
        #expect(rhythm.selfReportedScore == 100)
        #expect(story.selfReportedScore == 0)
        let rhythmJudgment = try #require(
            report.judgments.first { $0.perspective == "rhythm" }
        )
        let storyJudgment = try #require(
            report.judgments.first { $0.perspective == "story" }
        )
        #expect(storyJudgment.selected)
        #expect(!rhythmJudgment.selected)
        #expect(storyJudgment.deterministicScore > rhythmJudgment.deterministicScore)

        // Swapping the self-reported scores must not move any deterministic score.
        let swapped = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: LLMProviderSettings(kind: .deepseek, model: "deepseek-chat"),
            apiKey: "sk-test",
            proposalContext: fixture.proposalContext,
            enabled: true,
            send: { _ in
                councilWire(
                    rhythmSelfScore: 0,
                    storySelfScore: 100,
                    fixture: fixture
                )
            }
        )
        #expect(swapped.winner == "story")
        let swappedJudgments = Dictionary(
            uniqueKeysWithValues: swapped.judgments.map {
                ($0.perspective, $0.deterministicScore)
            }
        )
        #expect(swappedJudgments["rhythm"] == rhythmJudgment.deterministicScore)
        #expect(swappedJudgments["story"] == storyJudgment.deterministicScore)
    }

    @Test("missing key, missing transport, and failed calls fall back locally")
    func fallbacks() throws {
        let fixture = try makeCouncilFixture()
        let deepseek = LLMProviderSettings(kind: .deepseek, model: "deepseek-chat")
        let missingKey = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: deepseek,
            apiKey: "  ",
            proposalContext: fixture.proposalContext,
            enabled: true,
            send: nil
        )
        #expect(missingKey.mode == "fallback")
        #expect(missingKey.fallbackReason?.contains("API key") == true)
        #expect(missingKey.localReviews.count == 3)

        // Ollama needs no key, so the failure is transport, not credentials.
        let ollama = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: LLMProviderSettings(
                kind: .ollama,
                model: "llama3.2",
                baseURL: LLMProviderKind.ollama.defaultBaseURL
            ),
            apiKey: "",
            proposalContext: fixture.proposalContext,
            enabled: true,
            send: nil
        )
        #expect(ollama.mode == "fallback")
        #expect(ollama.fallbackReason == "agent sidecar unavailable")

        let threw = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: deepseek,
            apiKey: "sk-test",
            proposalContext: fixture.proposalContext,
            enabled: true,
            send: { _ in
                throw AgentClientError.transport("socket closed")
            }
        )
        #expect(threw.mode == "fallback")
        #expect(threw.fallbackReason?.contains("council failed") == true)
        #expect(threw.fallbackReason?.contains("socket closed") == true)

        let empty = CreativeCouncil.review(
            sequence: fixture.sequence,
            context: fixture.context,
            provider: deepseek,
            apiKey: "sk-test",
            proposalContext: fixture.proposalContext,
            enabled: true,
            send: { _ in
                CouncilWireResponse(
                    proposals: [],
                    peerReviews: [],
                    rejectedProposals: 2,
                    usage: AgentUsage(promptTokens: 3, completionTokens: 0, totalTokens: 3)
                )
            }
        )
        #expect(empty.mode == "fallback")
        #expect(empty.fallbackReason == "no valid council proposals")
        #expect(empty.rejectedProposals == 2)
        #expect(empty.usage.totalTokens == 3)
    }
}

@Suite("Blueprint library")
struct BlueprintLibraryTests {
    private func templateClip(
        assetID: AssetID,
        start: Double,
        duration: Double
    ) throws -> TemplateClip {
        let source = try TimeRange(
            start: try upgradeTime(0),
            end: try upgradeTime(duration)
        )
        let dest = try TimeRange(
            start: try upgradeTime(start),
            end: try upgradeTime(start + duration)
        )
        return TemplateClip(
            assetID: assetID,
            sourceRange: source,
            destRange: dest,
            kind: .video,
            motion: .none,
            muted: false
        )
    }

    @Test("every creative archetype compiles a blueprint from its beats")
    func creativeBlueprints() throws {
        let request = try CreativeRequest(
            topic: "城市夜跑",
            targetDuration: try upgradeTime(8),
            style: .energetic,
            pacing: .moderate,
            maxConcepts: 6,
            seed: 9
        )
        let concepts = try CreativeDirector().concepts(
            request: request,
            catalog: MediaCatalog(assets: [])
        )
        #expect(concepts.count == 6)
        for concept in concepts {
            let blueprint = try #require(concept.blueprint)
            #expect(blueprint.template == concept.archetype.rawValue)
            #expect(blueprint.slots.count == concept.beats.count)
            #expect(blueprint.slots.first?.anchor == .opening)
            #expect(blueprint.slots.last?.anchor == .closing)
            #expect(blueprint.requireDistinctAdjacentAssets)
            let encoded = try JSONEncoder().encode(concept)
            let restored = try JSONDecoder().decode(
                CreativeConcept.self,
                from: encoded
            )
            #expect(restored == concept)
        }
    }

    @Test("every template kind builds a blueprint with its narration rule")
    func templateBlueprints() throws {
        let assetID = AssetID()
        let first = try templateClip(assetID: assetID, start: 0, duration: 2)
        let second = try templateClip(assetID: assetID, start: 2, duration: 2)
        let total = try upgradeTime(4)
        for kind in EditTemplateKind.allCases {
            let speech = kind.needsNarration ? [first, second] : []
            let overlays = kind.needsNarration ? [] : [first, second]
            let blueprint = try #require(
                BlueprintLibrary.template(
                    kind: kind,
                    speech: speech,
                    overlays: overlays,
                    totalDuration: total
                )
            )
            #expect(blueprint.name == "template-\(kind.rawValue)")
            #expect(blueprint.template == kind.rawValue)
            #expect(blueprint.slots.count == 2)
            #expect(blueprint.slots.first?.anchor == .opening)
            #expect(blueprint.slots.last?.anchor == .closing)
            #expect(
                blueprint.requireDistinctAdjacentAssets == !kind.needsNarration
            )
        }
    }

    @Test("vlog planner attaches blueprint and music structure to the report")
    func vlogPlanRoundTrip() throws {
        let visual = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/visual.mov"),
            duration: try upgradeTime(10)
        )
        let music = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/music.wav"),
            duration: try upgradeTime(20)
        )
        let catalog = try MediaCatalog(assets: [visual, music])
        let structure = try upgradeMusicStructure()
        let request = TemplateRequest(
            title: "夜跑 Vlog",
            template: .vlog,
            targetDuration: try upgradeTime(6),
            musicAssetID: music.id
        )
        let plan = try TemplatePlanner().plan(
            request: request,
            analysis: nil,
            catalog: catalog,
            beats: nil,
            musicStructure: structure,
            search: { _ in [] }
        )
        #expect(plan.speech.count >= 2)
        #expect(plan.blueprint?.template == "vlog")
        #expect(plan.musicStructure == structure)
        #expect(plan.speech.allSatisfy { $0.assetID == visual.id })

        let data = try JSONEncoder().encode(plan)
        let restored = try JSONDecoder().decode(TemplatePlan.self, from: data)
        #expect(restored.blueprint == plan.blueprint)
        #expect(restored.musicStructure == structure)

        let score = TemplateEvaluator.evaluate(plan: plan)
        #expect(score.blueprintFit != nil)
        #expect(score.blueprintFindings != nil)
        #expect(score.musicSectionAlignment != nil)
        #expect(score.energyDensityFit != nil)
        let scoreData = try JSONEncoder().encode(score)
        let restoredScore = try JSONDecoder().decode(
            TemplateScore.self,
            from: scoreData
        )
        #expect(restoredScore == score)
    }
}

@Suite("Creative upgrade integration")
struct CreativeUpgradeIntegrationTests {
    @Test("edit agent feeds blueprint findings into review and score")
    func editAgentBlueprint() throws {
        let fixture = try makeAgentProject()
        let slots = [
            try BlueprintSlot(id: "hook", role: "hook"),
            try BlueprintSlot(id: "body", role: "body"),
            try BlueprintSlot(id: "payoff", role: "payoff")
        ]
        let blueprint = try EditBlueprint(
            name: "agent-check",
            slots: slots,
            requireDistinctAdjacentAssets: true
        )
        var request = agentRequest("finish the cut", fixture: fixture)
        request.blueprint = blueprint
        request.maxReviewRounds = 1
        let conversation = ScriptedConversation([
            scriptedFinal("Done."),
            scriptedFinal("Still done.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(request)
        #expect(outcome.reviewRounds == 1)
        #expect(outcome.findings.contains { $0.code == .blueprintMissingSlot })
        #expect(outcome.findings.contains { $0.code == .adjacentRepeat })
        let score = try #require(outcome.score)
        #expect(score.evaluatorVersion == EditScore.evaluatorVersion)
        #expect(score.blueprintFit != nil)
        let review = try #require(
            conversation.requests.last?.last { $0.role == .user }?.content
        )
        #expect(review.contains("blueprint_missing_slot"))
        #expect(review.contains("adjacent_repeat"))
    }

    @Test("auto cut report round-trips music structure and delivery check")
    func autoCutReportRoundTrip() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(musicID: fixture.musicID)
        let structure = try upgradeMusicStructure()
        let blueprint = try upgradeBlueprint(
            name: "autocut-check",
            template: "beat",
            slots: [try BlueprintSlot(id: "visuals", role: "visual")],
            allowExtraShots: true
        )
        let outcome = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate,
            musicStructure: structure,
            blueprint: blueprint
        ).run()
        #expect(outcome.winner.score.musicSectionAlignment != nil)
        #expect(outcome.winner.score.energyDensityFit != nil)
        #expect(outcome.winner.score.blueprintFit != nil)
        let delivery = DeliveryCheckReport(
            passed: true,
            issues: [
                DeliveryCheckIssue(
                    severity: .warning,
                    code: "no_audio_track",
                    message: "no audio"
                )
            ],
            durationSeconds: 15,
            width: 1920,
            height: 1080,
            frameRate: 30,
            videoTrackCount: 1,
            audioTrackCount: 0,
            sampledFrameCount: 9,
            blackFrameCount: 0,
            frozenTransitionCount: 0,
            integratedLufs: -14,
            truePeakDbtp: -1.2,
            silenceSeconds: nil
        )
        let report = AutoCutReport.make(
            outcome: outcome,
            brief: brief,
            beats: beats,
            export: nil,
            outputPath: "/tmp/out.mp4",
            fileSizeBytes: 123,
            musicStructure: structure,
            deliveryCheck: delivery
        )
        let data = try JSONEncoder().encode(report)
        let restored = try JSONDecoder().decode(AutoCutReport.self, from: data)
        #expect(restored.musicStructure == structure)
        #expect(restored.deliveryCheck == delivery)
        #expect(restored.winnerScore == outcome.winner.score)
        #expect(restored.winnerScore.evaluatorVersion == EditScore.evaluatorVersion)
        let json = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(json["music_structure"] != nil)
        #expect(json["delivery_check"] != nil)
    }
}

// swiftlint:enable file_length function_body_length
