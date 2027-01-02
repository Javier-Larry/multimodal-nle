// swiftlint:disable file_length
import Foundation
import Testing
import TimelineCore

private let linkGroupUUID = "77777777-7777-4777-8777-777777777777"
private let otherLinkGroupUUID = "88888888-8888-4888-8888-888888888888"

private func linkGroupID() throws -> UUID {
    try #require(UUID(uuidString: linkGroupUUID))
}

private func otherLinkGroupID() throws -> UUID {
    try #require(UUID(uuidString: otherLinkGroupUUID))
}

private func linkRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func linkTime(_ seconds: Int64) throws -> RationalTime {
    try RationalTime(num: seconds, den: 1)
}

private struct LinkedFixture {
    let project: Project
    let firstID: ClipID
    let secondID: ClipID
    let sequenceID: SequenceID
    let trackID: TrackID
    let group: UUID
    let otherGroup: UUID
}

private func linkedVideoClips(
    in project: Project,
    sequenceID: SequenceID,
    trackID: TrackID
) throws -> [Clip] {
    let sequence = try #require(project.sequences.first { $0.id == sequenceID })
    let track = try #require(sequence.tracks.first { $0.id == trackID })
    return track.clips
}

/// Two clips separated by a gap, so trim, slide, slip, and ripple edits are
/// all legal without touching the neighbor.
private func makeLinkedFixture() throws -> LinkedFixture {
    let group = try linkGroupID()
    let otherGroup = try otherLinkGroupID()
    let firstID = ClipID()
    let secondID = ClipID()
    let trackID = TrackID()
    let sequenceID = SequenceID()
    let first = try Clip(
        id: firstID,
        assetID: AssetID(),
        sourceRange: linkRange(100, 110),
        destRange: linkRange(0, 10),
        linkGroupID: group
    )
    let second = try Clip(
        id: secondID,
        assetID: AssetID(),
        sourceRange: linkRange(200, 210),
        destRange: linkRange(20, 30),
        linkGroupID: otherGroup
    )
    let track = try Track(id: trackID, kind: .video, clips: [first, second])
    let sequence = try Sequence(id: sequenceID, name: "Linked", tracks: [track])
    let project = try Project(
        frameRate: RationalTime(num: 24, den: 1),
        sequences: [sequence]
    )
    return LinkedFixture(
        project: project,
        firstID: firstID,
        secondID: secondID,
        sequenceID: sequenceID,
        trackID: trackID,
        group: group,
        otherGroup: otherGroup
    )
}

/// Adjacent clips, so a transition on the first clip and keyframes across the
/// full ten-second duration are all valid.
private func makeSetterFixture() throws -> LinkedFixture {
    let group = try linkGroupID()
    let otherGroup = try otherLinkGroupID()
    let firstID = ClipID()
    let secondID = ClipID()
    let trackID = TrackID()
    let sequenceID = SequenceID()
    let mask = try ClipMask(points: [
        try MaskPoint(x: 0, y: 0),
        try MaskPoint(x: 1, y: 0),
        try MaskPoint(x: 0.5, y: 1)
    ])
    let first = try Clip(
        id: firstID,
        assetID: AssetID(),
        sourceRange: linkRange(100, 110),
        destRange: linkRange(0, 10),
        masks: [mask],
        linkGroupID: group
    )
    let second = try Clip(
        id: secondID,
        assetID: AssetID(),
        sourceRange: linkRange(200, 210),
        destRange: linkRange(10, 20),
        linkGroupID: otherGroup
    )
    let track = try Track(id: trackID, kind: .video, clips: [first, second])
    let sequence = try Sequence(id: sequenceID, name: "Linked", tracks: [track])
    let project = try Project(
        frameRate: RationalTime(num: 24, den: 1),
        sequences: [sequence]
    )
    return LinkedFixture(
        project: project,
        firstID: firstID,
        secondID: secondID,
        sequenceID: sequenceID,
        trackID: trackID,
        group: group,
        otherGroup: otherGroup
    )
}

@Suite("Clip link groups")
// swiftlint:disable:next type_body_length
struct ClipLinkGroupTests {
    @Test("legacy JSON without linkGroupID decodes as nil")
    func legacyJSONDecodesNil() throws {
        let clipUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
        let assetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
        let json = """
        {
          "id": "\(clipUUID)",
          "assetID": "\(assetUUID)",
          "sourceRange": {
            "start": {"num": 0, "den": 1},
            "end": {"num": 5, "den": 1}
          },
          "destRange": {
            "start": {"num": 0, "den": 1},
            "end": {"num": 5, "den": 1}
          }
        }
        """
        let clip = try JSONDecoder().decode(Clip.self, from: Data(json.utf8))
        #expect(clip.linkGroupID == nil)
        #expect(clip.id.rawValue == UUID(uuidString: clipUUID))
        #expect(clip.assetID.rawValue == UUID(uuidString: assetUUID))
    }

    @Test("linkGroupID round-trips through JSON and is omitted when nil")
    func roundTrip() throws {
        let group = try linkGroupID()
        let linked = try Clip(
            assetID: AssetID(),
            sourceRange: linkRange(0, 5),
            destRange: linkRange(0, 5),
            linkGroupID: group
        )
        let data = try JSONEncoder().encode(linked)
        let root = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let rawGroup = try #require(root["linkGroupID"] as? String)
        #expect(UUID(uuidString: rawGroup) == group)

        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded == linked)
        #expect(decoded.linkGroupID == group)

        let unlinked = try Clip(
            assetID: AssetID(),
            sourceRange: linkRange(0, 5),
            destRange: linkRange(0, 5)
        )
        #expect(unlinked.linkGroupID == nil)
        let unlinkedData = try JSONEncoder().encode(unlinked)
        let unlinkedRoot = try #require(
            try JSONSerialization.jsonObject(with: unlinkedData) as? [String: Any]
        )
        #expect(unlinkedRoot["linkGroupID"] == nil)
        let decodedUnlinked = try JSONDecoder().decode(Clip.self, from: unlinkedData)
        #expect(decodedUnlinked.linkGroupID == nil)
    }

    @Test("split keeps the link group on both halves and leaves other clips intact")
    func splitPreserves() throws {
        let fixture = try makeLinkedFixture()
        let updated = try fixture.project.splittingClip(
            fixture.firstID,
            at: linkTime(4)
        )
        let clips = try linkedVideoClips(
            in: updated,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(clips.count == 3)
        let left = clips[0]
        let right = clips[1]
        let other = clips[2]
        #expect(left.id == fixture.firstID)
        #expect(left.linkGroupID == fixture.group)
        #expect(right.id != fixture.firstID)
        #expect(right.id != fixture.secondID)
        #expect(right.linkGroupID == fixture.group)
        #expect(other.id == fixture.secondID)
        #expect(other.linkGroupID == fixture.otherGroup)

        let original = try linkedVideoClips(
            in: fixture.project,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(original.map(\.id) == [fixture.firstID, fixture.secondID])
        #expect(original.map(\.linkGroupID) == [fixture.group, fixture.otherGroup])
    }

    @Test("trim, slide, and slip preserve the link group and foreign clip IDs")
    func trimSlideSlipPreserve() throws {
        let fixture = try makeLinkedFixture()

        let trimmed = try fixture.project.trimmingClip(
            fixture.firstID,
            sourceRange: linkRange(102, 110),
            destRange: linkRange(2, 10)
        )
        let trimClips = try linkedVideoClips(
            in: trimmed,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(trimClips.map(\.id) == [fixture.firstID, fixture.secondID])
        #expect(trimClips.map(\.linkGroupID) == [fixture.group, fixture.otherGroup])

        let slid = try fixture.project.slidingClip(fixture.firstID, to: linkTime(5))
        let slideClips = try linkedVideoClips(
            in: slid,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(slideClips.map(\.id) == [fixture.firstID, fixture.secondID])
        #expect(slideClips.map(\.linkGroupID) == [fixture.group, fixture.otherGroup])

        let slipped = try fixture.project.slippingClip(
            fixture.firstID,
            by: linkTime(1)
        )
        let slipClips = try linkedVideoClips(
            in: slipped,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(slipClips.map(\.id) == [fixture.firstID, fixture.secondID])
        #expect(slipClips.map(\.linkGroupID) == [fixture.group, fixture.otherGroup])
    }

    @Test("ripple delete keeps the link group on both remainders and shifted clips")
    func rippleDeletePreserves() throws {
        let fixture = try makeLinkedFixture()
        let updated = try fixture.project.rippleDeletingRange(
            linkRange(3, 7),
            in: fixture.sequenceID,
            track: fixture.trackID
        )
        let clips = try linkedVideoClips(
            in: updated,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(clips.count == 3)
        #expect(clips[0].id == fixture.firstID)
        #expect(clips[0].linkGroupID == fixture.group)
        #expect(clips[1].id != fixture.firstID)
        #expect(clips[1].id != fixture.secondID)
        #expect(clips[1].linkGroupID == fixture.group)
        #expect(clips[2].id == fixture.secondID)
        #expect(clips[2].linkGroupID == fixture.otherGroup)
    }

    @Test("insert and overwrite splits preserve the link group on remainder clips")
    // swiftlint:disable:next function_body_length
    func insertAndOverwritePreserve() throws {
        let fixture = try makeLinkedFixture()
        let insertedGroup = UUID()

        let inserted = try fixture.project.insertingClip(
            assetID: AssetID(),
            sourceRange: linkRange(0, 2),
            at: linkTime(4),
            in: fixture.sequenceID,
            track: fixture.trackID,
            linkGroupID: insertedGroup
        )
        let insertClips = try linkedVideoClips(
            in: inserted,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(insertClips.count == 4)
        #expect(insertClips[0].id == fixture.firstID)
        #expect(insertClips[0].linkGroupID == fixture.group)
        #expect(insertClips[1].id != fixture.firstID)
        #expect(insertClips[1].id != fixture.secondID)
        #expect(insertClips[1].linkGroupID == insertedGroup)
        #expect(insertClips[2].id != fixture.firstID)
        #expect(insertClips[2].id != fixture.secondID)
        #expect(insertClips[2].linkGroupID == fixture.group)
        #expect(insertClips[3].id == fixture.secondID)
        #expect(insertClips[3].linkGroupID == fixture.otherGroup)

        let overwriteGroup = UUID()
        let overwritten = try fixture.project.overwritingClip(
            assetID: AssetID(),
            sourceRange: linkRange(0, 2),
            destRange: linkRange(4, 6),
            in: fixture.sequenceID,
            track: fixture.trackID,
            linkGroupID: overwriteGroup
        )
        let overwriteClips = try linkedVideoClips(
            in: overwritten,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(overwriteClips.count == 4)
        #expect(overwriteClips[0].id == fixture.firstID)
        #expect(overwriteClips[0].linkGroupID == fixture.group)
        #expect(overwriteClips[1].id != fixture.firstID)
        #expect(overwriteClips[1].id != fixture.secondID)
        #expect(overwriteClips[1].linkGroupID == overwriteGroup)
        #expect(overwriteClips[2].id != fixture.firstID)
        #expect(overwriteClips[2].id != fixture.secondID)
        #expect(overwriteClips[2].linkGroupID == fixture.group)
        #expect(overwriteClips[3].id == fixture.secondID)
        #expect(overwriteClips[3].linkGroupID == fixture.otherGroup)
    }

    @Test("every clip setter preserves the link group and foreign clip IDs")
    // swiftlint:disable:next function_body_length
    func settersPreserve() throws {
        let fixture = try makeSetterFixture()
        let firstClip = try #require(
            try linkedVideoClips(
                in: fixture.project,
                sequenceID: fixture.sequenceID,
                trackID: fixture.trackID
            ).first
        )
        let maskID = try #require(firstClip.masks.first?.id)
        let maskPoints = [
            try MaskPoint(x: 0, y: 0),
            try MaskPoint(x: 1, y: 0),
            try MaskPoint(x: 0.5, y: 1)
        ]
        let mask = try ClipMask(points: maskPoints)
        let animation = try ClipAnimation(tracks: [
            try TransformTrack(
                property: .opacity,
                keyframes: [
                    try TransformKeyframe(time: .zero, value: 0),
                    try TransformKeyframe(time: linkTime(10), value: 1)
                ]
            )
        ])
        let audio = try ClipAudioSettings(
            gain: 0.5,
            fadeIn: linkTime(1),
            fadeOut: linkTime(1)
        )
        let color = try ClipColorGrade(exposure: 0.5)
        let lut = try ClipLUT(path: "/tmp/look.cube", gridSize: 17)
        let chromaKey = try ClipChromaKey()
        let secondaryGrade = try ClipSecondaryGrade(
            hueCenter: 0.3,
            hueWidth: 0.1,
            grade: try ClipColorGrade(exposure: 0.2)
        )
        let transition = try Transition(kind: .crossDissolve, duration: linkTime(1))
        let blur = try ClipEffect(kind: .blur, amount: 4)
        let operations: [(String, (Project) throws -> Project)] = [
            ("speed", {
                try $0.settingClipSpeed(
                    fixture.firstID,
                    to: try ClipSpeed(num: 2, den: 1)
                )
            }),
            ("transform", {
                try $0.settingClipTransform(
                    fixture.firstID,
                    transform: ClipTransform(scale: 1.5)
                )
            }),
            ("animation", {
                try $0.settingClipAnimation(fixture.firstID, animation: animation)
            }),
            ("audio", {
                try $0.settingClipAudio(fixture.firstID, audio: audio)
            }),
            ("color", {
                try $0.settingClipColor(fixture.firstID, color: color)
            }),
            ("lut", {
                try $0.settingClipLUT(fixture.firstID, lut: lut)
            }),
            ("chromaKey", {
                try $0.settingClipChromaKey(fixture.firstID, chromaKey: chromaKey)
            }),
            ("secondaryGrade", {
                try $0.settingClipSecondaryGrade(
                    fixture.firstID,
                    secondaryGrade: secondaryGrade
                )
            }),
            ("masks", {
                try $0.settingClipMasks(fixture.firstID, masks: [mask])
            }),
            ("maskKeyframes", {
                try $0.settingClipMaskKeyframes(
                    fixture.firstID,
                    maskID: maskID,
                    keyframes: []
                )
            }),
            ("audioMode", {
                try $0.settingClipAudioMode(fixture.firstID, audioMode: .muted)
            }),
            ("blendMode", {
                try $0.settingClipBlendMode(fixture.firstID, blendMode: .screen)
            }),
            ("transition", {
                try $0.settingClipTransition(fixture.firstID, transition: transition)
            }),
            ("effects", {
                try $0.settingClipEffects(fixture.firstID, effects: [blur])
            })
        ]

        for (name, operation) in operations {
            let updated = try operation(fixture.project)
            let clips = try linkedVideoClips(
                in: updated,
                sequenceID: fixture.sequenceID,
                trackID: fixture.trackID
            )
            #expect(clips.count == 2, "\(name)")
            guard clips.count == 2 else { continue }
            #expect(clips[0].id == fixture.firstID, "\(name)")
            #expect(clips[0].linkGroupID == fixture.group, "\(name)")
            #expect(clips[1].id == fixture.secondID, "\(name)")
            #expect(clips[1].linkGroupID == fixture.otherGroup, "\(name)")
        }
    }

    @Test("text setter preserves the link group on text clips")
    func textSetterPreserves() throws {
        let group = try linkGroupID()
        let otherGroup = try otherLinkGroupID()
        let firstID = ClipID()
        let secondID = ClipID()
        let first = try Clip(
            id: firstID,
            assetID: AssetID(),
            sourceKind: .text,
            text: try ClipText(content: "旧标题"),
            sourceRange: linkRange(0, 10),
            destRange: linkRange(0, 10),
            linkGroupID: group
        )
        let second = try Clip(
            id: secondID,
            assetID: AssetID(),
            sourceKind: .text,
            text: try ClipText(content: "另一段"),
            sourceRange: linkRange(10, 20),
            destRange: linkRange(10, 20),
            linkGroupID: otherGroup
        )
        let trackID = TrackID()
        let sequenceID = SequenceID()
        let track = try Track(id: trackID, kind: .video, clips: [first, second])
        let sequence = try Sequence(id: sequenceID, name: "Text", tracks: [track])
        let project = try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: [sequence]
        )

        let updated = try project.settingClipText(
            firstID,
            text: try ClipText(content: "新标题")
        )
        let clips = try linkedVideoClips(
            in: updated,
            sequenceID: sequenceID,
            trackID: trackID
        )
        #expect(clips.map(\.id) == [firstID, secondID])
        #expect(clips.map(\.linkGroupID) == [group, otherGroup])
        #expect(clips[0].text?.content == "新标题")
    }

    @Test("settingClipLinkGroupID links and unlinks one clip without changing IDs")
    func linkGroupSetter() throws {
        let fixture = try makeLinkedFixture()
        let freshGroup = UUID()
        let linked = try fixture.project.settingClipLinkGroupID(
            fixture.firstID,
            to: freshGroup
        )
        let linkedClips = try linkedVideoClips(
            in: linked,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(linkedClips.map(\.id) == [fixture.firstID, fixture.secondID])
        #expect(linkedClips.map(\.linkGroupID) == [freshGroup, fixture.otherGroup])

        let cleared = try linked.settingClipLinkGroupID(fixture.firstID, to: nil)
        let clearedClips = try linkedVideoClips(
            in: cleared,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(clearedClips.map(\.id) == [fixture.firstID, fixture.secondID])
        #expect(clearedClips.map(\.linkGroupID) == [nil, fixture.otherGroup])

        let originalClips = try linkedVideoClips(
            in: fixture.project,
            sequenceID: fixture.sequenceID,
            trackID: fixture.trackID
        )
        #expect(originalClips.map(\.linkGroupID) == [fixture.group, fixture.otherGroup])
    }
}
