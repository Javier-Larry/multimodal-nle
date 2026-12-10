import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine pipeline effects")
struct ToolEnginePipelineEffectTests {
    @Test("a LUT can be set and cleared with null")
    func lutLifecycle() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let lut = apply(
            &engine,
            .setClipLUT(
                SetClipLUTArgs(
                    clipID: clipID,
                    lut: LUTPatch(
                        path: "/tmp/warm.cube",
                        gridSize: 17,
                        strength: 0.6
                    )
                )
            )
        )
        #expect(lut.isOK, "\(String(describing: lut.error))")
        let reference = try #require(try firstVideoClip(in: engine.project).lut)
        #expect(reference.gridSize == 17)
        #expect(reference.strength == 0.6)

        let cleared = apply(
            &engine,
            .setClipLUT(SetClipLUTArgs(clipID: clipID, lut: nil))
        )
        #expect(cleared.isOK)
        #expect(try firstVideoClip(in: engine.project).lut == nil)
    }

    @Test("a chroma key can be set and cleared with null")
    func chromaKeyLifecycle() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let key = apply(
            &engine,
            .setClipChromaKey(
                SetClipChromaKeyArgs(
                    clipID: clipID,
                    chromaKey: ChromaKeyPatch(
                        keyColor: ColorRGBPatch(red: 0, green: 1, blue: 0),
                        tolerance: 0.3,
                        spill: 0.9
                    )
                )
            )
        )
        #expect(key.isOK, "\(String(describing: key.error))")
        let chroma = try #require(
            try firstVideoClip(in: engine.project).chromaKey
        )
        #expect(chroma.tolerance == 0.3)
        #expect(chroma.spill == 0.9)

        let cleared = apply(
            &engine,
            .setClipChromaKey(
                SetClipChromaKeyArgs(clipID: clipID, chromaKey: nil)
            )
        )
        #expect(cleared.isOK)
        #expect(try firstVideoClip(in: engine.project).chromaKey == nil)
    }

    @Test("masks replace as a set and an empty array clears them")
    func masks() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)
        let patch = MaskPatch(
            points: [
                MaskPointPatch(x: 0.1, y: 0.1),
                MaskPointPatch(x: 0.9, y: 0.1),
                MaskPointPatch(x: 0.5, y: 0.9)
            ],
            feather: 0.02,
            isInverted: true
        )

        let set = apply(
            &engine,
            .setClipMasks(SetClipMasksArgs(clipID: clipID, masks: [patch]))
        )
        #expect(set.isOK, "\(String(describing: set.error))")
        let masks = try firstVideoClip(in: engine.project).masks
        #expect(masks.count == 1)
        #expect(masks.first?.feather == 0.02)
        #expect(masks.first?.isInverted == true)
        #expect(masks.first?.points.count == 3)

        let invalid = apply(
            &engine,
            .setClipMasks(
                SetClipMasksArgs(
                    clipID: clipID,
                    masks: [
                        MaskPatch(
                            points: [MaskPointPatch(x: 0.1, y: 0.1)]
                        )
                    ]
                )
            )
        )
        #expect(!invalid.isOK)
        #expect(invalid.error?.code == .invalidArgument)

        let cleared = apply(
            &engine,
            .setClipMasks(SetClipMasksArgs(clipID: clipID, masks: []))
        )
        #expect(cleared.isOK)
        #expect(try firstVideoClip(in: engine.project).masks.isEmpty)
    }

    @Test("a missing clip reports not_found")
    func missingClip() throws {
        var engine = ToolEngine(project: try makeProject())
        let missing = ClipID()

        let result = apply(
            &engine,
            .setClipColor(
                SetClipColorArgs(
                    clipID: missing,
                    color: ColorPatch(exposure: 1)
                )
            )
        )

        #expect(!result.isOK)
        #expect(result.error?.code == .notFound)
        #expect(result.timelineVersion == 0)
    }

    @Test("effect tools commit once inside a plan")
    func plan() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let result = engine.apply(
            ToolPlan(
                planID: UUID(),
                expectedTimelineVersion: 0,
                invocations: [
                    .setClipColor(
                        SetClipColorArgs(
                            clipID: clipID,
                            color: ColorPatch(exposure: 1)
                        )
                    ),
                    .setClipTransform(
                        SetClipTransformArgs(
                            clipID: clipID,
                            transform: TransformPatch(scale: 1.5)
                        )
                    ),
                    .setClipMasks(
                        SetClipMasksArgs(
                            clipID: clipID,
                            masks: [
                                MaskPatch(
                                    points: [
                                        MaskPointPatch(x: 0, y: 0),
                                        MaskPointPatch(x: 1, y: 0),
                                        MaskPointPatch(x: 1, y: 1)
                                    ]
                                )
                            ]
                        )
                    )
                ]
            )
        )

        #expect(result.isOK, "\(String(describing: result.error))")
        #expect(result.timelineVersion == 1)
        let clip = try firstVideoClip(in: engine.project)
        #expect(clip.color.exposure == 1)
        #expect(clip.transform.scale == 1.5)
        #expect(clip.masks.count == 1)
    }

    @Test("JSON arguments use snake_case and require nullable keys")
    func jsonArguments() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let set = engine.apply(callJSON: Data("""
        {
          "tool": "set_clip_chroma_key",
          "arguments": {
            "clip_id": "\(clipID)",
            "chroma_key": {
              "key_color": { "red": 0, "green": 0, "blue": 1 },
              "tolerance": 0.15
            }
          },
          "expected_timeline_version": 0
        }
        """.utf8))
        #expect(set.isOK, "\(String(describing: set.error))")

        let missing = engine.apply(callJSON: Data("""
        {
          "tool": "set_clip_lut",
          "arguments": { "clip_id": "\(clipID)" },
          "expected_timeline_version": 1
        }
        """.utf8))
        #expect(!missing.isOK)
        #expect(missing.error?.code == .invalidArgument)
        #expect(missing.timelineVersion == 1)

        let cleared = engine.apply(callJSON: Data("""
        {
          "tool": "set_clip_chroma_key",
          "arguments": { "clip_id": "\(clipID)", "chroma_key": null },
          "expected_timeline_version": 1
        }
        """.utf8))
        #expect(cleared.isOK)
        #expect(try firstVideoClip(in: engine.project).chromaKey == nil)
    }

    @Test("get_timeline exposes the applied effect fields")
    func timelineExposesEffects() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        _ = apply(
            &engine,
            .setClipColor(
                SetClipColorArgs(
                    clipID: clipID,
                    color: ColorPatch(exposure: 1.25)
                )
            )
        )
        let read = apply(
            &engine,
            .getTimeline(GetTimelineArgs(sequenceID: sequenceID))
        )

        let data = try JSONEncoder().encode(try #require(read.result))
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("\"exposure\":1.25"))
        #expect(read.timelineVersion == 1)
    }
}
