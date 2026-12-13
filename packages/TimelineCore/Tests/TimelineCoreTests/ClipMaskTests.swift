import Foundation
import Testing
import TimelineCore

private func maskRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: rt(start), end: rt(end))
}

private func maskProject(_ clip: Clip) throws -> Project {
    let track = try Track(kind: .video, clips: [clip])
    return try Project(
        frameRate: rt(30),
        sequences: [try Sequence(name: "Mask", tracks: [track])]
    )
}

private func onlyMaskClip(in project: Project) throws -> Clip {
    try #require(project.sequences.first?.tracks.first?.clips.first)
}

private func triangle() throws -> [MaskPoint] {
    [
        try MaskPoint(x: 0.1, y: 0.1),
        try MaskPoint(x: 0.9, y: 0.1),
        try MaskPoint(x: 0.5, y: 0.9)
    ]
}

@Suite("Clip mask")
struct ClipMaskTests {
    @Test("a mask needs a closed polygon and finite coordinates")
    func validatesPoints() {
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(points: [])
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(
                points: [
                    try MaskPoint(x: 0.1, y: 0.1),
                    try MaskPoint(x: 0.9, y: 0.9)
                ]
            )
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try MaskPoint(x: -0.1, y: 0.5)
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try MaskPoint(x: 0.5, y: 1.1)
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try MaskPoint(x: .infinity, y: 0.5)
        }
    }

    @Test("feather is bounded and points are capped")
    func validatesFeatherAndCount() throws {
        let points = try triangle()
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(points: points, feather: -0.1)
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(points: points, feather: 0.6)
        }

        let many = try (0..<257).map { index in
            try MaskPoint(
                x: Double(index % 17) / 17,
                y: Double(index / 17) / 17
            )
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(points: many)
        }
    }

    @Test("duplicate mask IDs are rejected on the clip")
    func rejectsDuplicateIDs() throws {
        let points = try triangle()
        let mask = try ClipMask(points: points)
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try Clip(
                assetID: AssetID(),
                sourceRange: try maskRange(0, 4),
                destRange: try maskRange(0, 4),
                masks: [mask, mask]
            )
        }
    }

    @Test("JSON round-trips masks and omits the default empty list")
    func jsonRoundTrip() throws {
        let mask = try ClipMask(
            points: try triangle(),
            feather: 0.05,
            isInverted: true
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try maskRange(0, 4),
            destRange: try maskRange(0, 4),
            masks: [mask]
        )

        let data = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded == clip)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("\"masks\""))
        #expect(text.contains("\"feather\""))

        let plain = try Clip(
            assetID: AssetID(),
            sourceRange: try maskRange(0, 4),
            destRange: try maskRange(0, 4)
        )
        let plainText = try #require(
            String(
                data: try JSONEncoder().encode(plain),
                encoding: .utf8
            )
        )
        #expect(!plainText.contains("\"masks\""))
    }

    @Test("decoding rejects an invalid mask")
    func decoderRejectsInvalidMask() {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                ClipMask.self,
                from: Data(
                    #"{"points":[{"x":0.1,"y":0.1},{"x":0.9,"y":0.9}]}"#.utf8
                )
            )
        }
    }

    @Test("edits preserve masks and setters replace them")
    func editsPreserveMasks() throws {
        let mask = try ClipMask(points: try triangle(), feather: 0.02)
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try maskRange(0, 4),
            destRange: try maskRange(0, 4),
            masks: [mask]
        )
        let project = try maskProject(clip)

        let split = try project.splittingClip(clip.id, at: rt(2))
        let parts = try #require(split.sequences.first?.tracks.first?.clips)
        #expect(parts.allSatisfy { $0.masks == [mask] })

        let trimmed = try project.trimmingClip(
            clip.id,
            sourceRange: try maskRange(1, 4),
            destRange: try maskRange(1, 4)
        )
        #expect(try onlyMaskClip(in: trimmed).masks == [mask])

        let faster = try project.settingClipSpeed(
            clip.id,
            to: try ClipSpeed(num: 2, den: 1)
        )
        #expect(try onlyMaskClip(in: faster).masks == [mask])

        let replaced = try project.settingClipMasks(clip.id, masks: [])
        #expect(try onlyMaskClip(in: replaced).masks.isEmpty)

        let restored = try replaced.settingClipMasks(clip.id, masks: [mask])
        #expect(try onlyMaskClip(in: restored).masks == [mask])
    }

    @Test("smoothing is bounded and survives JSON")
    func smoothing() throws {
        let mask = try ClipMask(points: try triangle(), smoothing: 0.5)
        let data = try JSONEncoder().encode(mask)
        let decoded = try JSONDecoder().decode(ClipMask.self, from: data)
        #expect(decoded == mask)
        #expect(decoded.smoothing == 0.5)
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(points: try triangle(), smoothing: 1.2)
        }
    }

    @Test("bezier handles round-trip and are bounded")
    func handles() throws {
        let handle = try MaskHandle(dx: 0.1, dy: -0.2)
        let point = try MaskPoint(x: 0.5, y: 0.5, outHandle: handle)
        let data = try JSONEncoder().encode(point)
        let decoded = try JSONDecoder().decode(MaskPoint.self, from: data)
        #expect(decoded == point)
        #expect(decoded.outHandle == handle)
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try MaskHandle(dx: 0.8, dy: 0)
        }
    }
}
