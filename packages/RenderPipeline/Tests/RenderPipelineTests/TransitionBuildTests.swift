import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func sourceRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 10),
        end: RationalTime(num: end, den: 10)
    )
}

private func makeTransitionPlan(
    assetID: AssetID,
    firstSource: TimeRange,
    secondSource: TimeRange
) throws -> CompositionPlan {
    let transition = try Transition(
        kind: .crossDissolve,
        duration: RationalTime(num: 2, den: 10)
    )
    let first = try Clip(
        assetID: assetID,
        sourceRange: firstSource,
        destRange: sourceRange(0, 2),
        transitionOut: transition
    )
    let second = try Clip(
        assetID: assetID,
        sourceRange: secondSource,
        destRange: sourceRange(2, 4)
    )
    let track = try Track(kind: .video, clips: [first, second])
    return try CompositionPlan.make(
        sequence: try Sequence(name: "Transition build", tracks: [track])
    )
}

@Suite("Transition build")
struct TransitionBuildTests {
    @Test("a transition gets an overlay track when a handle exists")
    @MainActor
    func createsOverlay() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-transition-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeSolidVideo(at: url, color: .red)
        let assetID = AssetID()
        let plan = try makeTransitionPlan(
            assetID: assetID,
            firstSource: sourceRange(0, 2),
            secondSource: sourceRange(0, 2)
        )
        let build = try await AVCompositionBuilder().makeBuild(
            plan: plan,
            assets: [assetID: url]
        )

        #expect(build.transitions.count == 1)
        #expect(build.transitions[0].duration == (try RationalTime(num: 2, den: 10)))
    }

    @Test("a transition is shortened to the available outgoing handle")
    @MainActor
    func shortensToHandle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-transition-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeSolidVideo(at: url, color: .red)
        let assetID = AssetID()
        let plan = try makeTransitionPlan(
            assetID: assetID,
            firstSource: sourceRange(2, 4),
            secondSource: sourceRange(0, 2)
        )
        let build = try await AVCompositionBuilder().makeBuild(
            plan: plan,
            assets: [assetID: url]
        )

        #expect(build.transitions.count == 1)
        #expect(build.transitions[0].duration == (try RationalTime(num: 1, den: 10)))
    }

    @Test("a transition without a handle becomes a hard cut")
    @MainActor
    func fallsBackToCut() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-transition-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeSolidVideo(at: url, color: .red)
        let assetID = AssetID()
        let plan = try makeTransitionPlan(
            assetID: assetID,
            firstSource: sourceRange(3, 5),
            secondSource: sourceRange(0, 2)
        )
        let build = try await AVCompositionBuilder().makeBuild(
            plan: plan,
            assets: [assetID: url]
        )

        #expect(build.transitions.isEmpty)
    }
}
