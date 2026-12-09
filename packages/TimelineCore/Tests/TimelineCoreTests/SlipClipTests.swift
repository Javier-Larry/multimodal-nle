import Testing
import TimelineCore

@Suite("Slip clip")
struct SlipClipTests {
    @Test("slips content forward and keeps the destination range")
    func slipsForward() throws {
        let project = try makeEditProject()
        let clipID = try editFirstClipID()

        let result = try project.slippingClip(clipID, by: editTime(2))

        let clip = try #require(try editVideoClips(in: result).first)
        #expect(clip.id == clipID)
        #expect(clip.destRange == (try editRange(0, 10)))
        #expect(clip.sourceRange == (try editRange(102, 112)))
    }

    @Test("slips content backward")
    func slipsBackward() throws {
        let project = try makeEditProject()

        let result = try project.slippingClip(editFirstClipID(), by: try editTime(-2))

        let clip = try #require(try editVideoClips(in: result).first)
        #expect(clip.sourceRange == (try editRange(98, 108)))
        #expect(clip.destRange == (try editRange(0, 10)))
    }

    @Test("rejects a slip that would start before zero")
    func rejectsNegativeSource() throws {
        let project = try makeEditProject()

        #expect(throws: TimelineEditError.sourceRangeOutsideAsset) {
            _ = try project.slippingClip(editFirstClipID(), by: try editTime(-101))
        }
    }

    @Test("rejects a slip outside the supplied asset duration")
    func rejectsOutsideAssetDuration() throws {
        let project = try makeEditProject()
        let assetRange = try editRange(0, 500)

        #expect(throws: TimelineEditError.sourceRangeOutsideAsset) {
            _ = try project.slippingClip(editFirstClipID(), by: editTime(400), within: assetRange)
        }
        #expect(throws: TimelineEditError.sourceRangeOutsideAsset) {
            _ = try project.slippingClip(editFirstClipID(), by: try editTime(-101), within: assetRange)
        }
    }

    @Test("accepts a slip inside the supplied asset duration")
    func acceptsInsideAssetDuration() throws {
        let project = try makeEditProject()

        let result = try project.slippingClip(
            editFirstClipID(),
            by: editTime(50),
            within: editRange(0, 500)
        )

        let clip = try #require(try editVideoClips(in: result).first)
        #expect(clip.sourceRange == (try editRange(150, 160)))
    }

    @Test("allows an unbounded slip for synthetic clips")
    func allowsUnboundedSlip() throws {
        let project = try makeEditProject()

        let result = try project.slippingClip(editFirstClipID(), by: editTime(900))

        let clip = try #require(try editVideoClips(in: result).first)
        #expect(clip.sourceRange == (try editRange(1000, 1010)))
    }

    @Test("rejects an unknown clip")
    func rejectsUnknownClip() throws {
        let project = try makeEditProject()
        let missing = ClipID()

        #expect(throws: TimelineEditError.clipNotFound(missing)) {
            _ = try project.slippingClip(missing, by: editTime(1))
        }
    }

    @Test("preserves sequence markers")
    func preservesMarkers() throws {
        let marker = Marker(time: try editTime(3), name: "Beat")
        let project = try makeEditProject().addingMarker(marker, to: editSequenceID())

        let result = try project.slippingClip(editFirstClipID(), by: editTime(2))

        #expect(result.sequences.first?.markers == [marker])
    }
}
