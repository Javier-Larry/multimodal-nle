import Foundation
import Testing
import TimelineCore

@Suite("Clip secondary grade")
struct ClipSecondaryGradeTests {
    private func makeSecondary() throws -> ClipSecondaryGrade {
        try ClipSecondaryGrade(
            hueCenter: 0.05,
            hueWidth: 0.1,
            softness: 0.05,
            saturationLow: 0.2,
            saturationHigh: 0.9,
            luminanceLow: 0.1,
            luminanceHigh: 0.8,
            grade: try ClipColorGrade(exposure: 0.5, saturation: 0.5)
        )
    }

    @Test("validates qualifier ranges and ordering")
    func validatesRanges() throws {
        let grade = try ClipColorGrade(saturation: 0.5)
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipSecondaryGrade(hueCenter: 1.1, hueWidth: 0.1, grade: grade)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipSecondaryGrade(hueCenter: 0.5, hueWidth: 0.6, grade: grade)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipSecondaryGrade(
                hueCenter: 0.5,
                hueWidth: 0.1,
                softness: 0.3,
                grade: grade
            )
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipSecondaryGrade(
                hueCenter: 0.5,
                hueWidth: 0.1,
                saturationLow: 0.8,
                saturationHigh: 0.2,
                grade: grade
            )
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipSecondaryGrade(
                hueCenter: 0.5,
                hueWidth: 0.1,
                luminanceLow: -0.1,
                grade: grade
            )
        }
        #expect(try makeSecondary().grade.saturation == 0.5)
    }

    @Test("old clips decode without a secondary grade")
    func oldClipDecodes() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: rt(0), end: rt(4)),
            destRange: try TimeRange(start: rt(0), end: rt(4))
        )
        #expect(clip.secondaryGrade == nil)
        let data = try JSONEncoder().encode(clip)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("secondaryGrade") == false)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded.secondaryGrade == nil)
    }

    @Test("secondary grade round-trips through JSON")
    func roundTrips() throws {
        let secondary = try makeSecondary()
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: rt(0), end: rt(4)),
            destRange: try TimeRange(start: rt(0), end: rt(4)),
            secondaryGrade: secondary
        )
        let data = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded.secondaryGrade == secondary)
    }

    @Test("split and trim keep the secondary grade")
    func editsPreserveSecondary() throws {
        let secondary = try makeSecondary()
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: rt(0), end: rt(4)),
            destRange: try TimeRange(start: rt(0), end: rt(4)),
            secondaryGrade: secondary
        )
        let track = try Track(kind: .video, clips: [clip])
        let project = try Project(
            frameRate: rt(30),
            sequences: [try Sequence(name: "Secondary", tracks: [track])]
        )
        let split = try project.splittingClip(clip.id, at: rt(2))
        let clips = try #require(split.sequences.first?.tracks.first?.clips)
        #expect(clips.count == 2)
        #expect(clips.allSatisfy { $0.secondaryGrade == secondary })
    }

    @Test("nested clips reject secondary grade because the placement stays neutral")
    func nestedRejectsSecondary() throws {
        let child = try Sequence(name: "Child")
        let clipID = ClipID()
        let placement = try Clip(
            id: clipID,
            assetID: AssetID(),
            sourceKind: .sequence,
            nestedSequenceID: child.id,
            sourceRange: try TimeRange(start: rt(0), end: rt(4)),
            destRange: try TimeRange(start: rt(0), end: rt(4))
        )
        #expect(placement.secondaryGrade == nil)
        #expect(throws: TimelineModelError.invalidNestedSequence) {
            _ = try Clip(
                id: clipID,
                assetID: AssetID(),
                sourceKind: .sequence,
                nestedSequenceID: child.id,
                sourceRange: try TimeRange(start: rt(0), end: rt(4)),
                destRange: try TimeRange(start: rt(0), end: rt(4)),
                secondaryGrade: try makeSecondary()
            )
        }
    }
}

@Suite("Secondary grade project setter")
struct SecondaryGradeSetterTests {
    @Test("setting and clearing the secondary grade validates and edits")
    func setsAndClears() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: rt(0), end: rt(4)),
            destRange: try TimeRange(start: rt(0), end: rt(4))
        )
        let track = try Track(kind: .video, clips: [clip])
        var project = try Project(
            frameRate: rt(30),
            sequences: [try Sequence(name: "S", tracks: [track])]
        )
        let secondary = try ClipSecondaryGrade(
            hueCenter: 0.2,
            hueWidth: 0.1,
            grade: try ClipColorGrade(exposure: 0.5)
        )
        project = try project.settingClipSecondaryGrade(clip.id, secondaryGrade: secondary)
        #expect(project.sequences[0].tracks[0].clips[0].secondaryGrade == secondary)
        project = try project.settingClipSecondaryGrade(clip.id, secondaryGrade: nil)
        #expect(project.sequences[0].tracks[0].clips[0].secondaryGrade == nil)
        let missing = ClipID()
        #expect(throws: TimelineEditError.clipNotFound(missing)) {
            _ = try project.settingClipSecondaryGrade(missing, secondaryGrade: secondary)
        }
    }
}
