import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func temporaryMediaDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("motion-tracking-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )
    return directory
}

@Suite("Motion tracker")
struct MotionTrackingTests {
    @Test("follows a moving rectangle through sampled frames")
    func tracksMovingRectangle() async throws {
        let directory = try temporaryMediaDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("square.mov")
        try await TestMediaFactory.makeMovingSquareVideo(at: url, duration: 3)

        let range = try TimeRange(
            start: .zero,
            end: RationalTime(num: 3, den: 1)
        )
        let options = MotionTrackingOptions(
            sampleInterval: 0.1,
            maxSamples: 40,
            analysisLongEdge: 320,
            minimumConfidence: 0.05,
            redetectFaces: false,
            trackingLevel: .fast
        )
        let target = TrackingTarget.rect(
            CGRect(
                x: 20.0 / 160.0,
                y: 45.0 / 120.0,
                width: 30.0 / 160.0,
                height: 30.0 / 120.0
            )
        )
        let path = try await MotionTracker.track(
            assetURL: url,
            sourceRange: range,
            target: target,
            options: options
        )

        let valid = path.validSamples
        #expect(valid.count >= 20)
        #expect(path.samples.count == 31)
        let first = try #require(valid.first)
        let last = try #require(valid.last)
        #expect(abs(first.centerX - 35.0 / 160.0) < 0.05)
        #expect(last.centerX > first.centerX + 0.4)
        #expect(abs(last.centerX - 122.0 / 160.0) < 0.15)
        #expect(abs(last.centerY - 0.5) < 0.15)
    }

    @Test("reports no target when face detection finds nothing")
    func noFace() async throws {
        let directory = try temporaryMediaDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("square.mov")
        try await TestMediaFactory.makeMovingSquareVideo(at: url, duration: 1)

        let range = try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 1)
        )
        await #expect(throws: MotionTrackingError.noTargetFound) {
            _ = try await MotionTracker.track(
                assetURL: url,
                sourceRange: range,
                target: .face,
                options: MotionTrackingOptions(
                    sampleInterval: 0.1,
                    maxSamples: 10,
                    redetectFaces: true
                )
            )
        }
    }

    @Test("rejects invalid rectangles, ranges, and missing files")
    func rejectsInvalidInput() throws {
        let range = try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 1)
        )
        let url = URL(fileURLWithPath: "/nonexistent/tracking.mov")
        #expect(throws: MotionTrackingError.invalidTarget) {
            _ = try MotionTracker.trackSynchronously(
                assetURL: url,
                sourceRange: range,
                target: .rect(CGRect(x: 0.1, y: 0.1, width: 0.001, height: 0.2))
            )
        }
        #expect(throws: MotionTrackingError.invalidRange) {
            _ = try MotionTracker.trackSynchronously(
                assetURL: url,
                sourceRange: try TimeRange(start: .zero, end: .zero),
                target: .face
            )
        }
        #expect(throws: MotionTrackingError.unreadableAsset) {
            _ = try MotionTracker.trackSynchronously(
                assetURL: url,
                sourceRange: range,
                target: .rect(CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2))
            )
        }
    }
}
