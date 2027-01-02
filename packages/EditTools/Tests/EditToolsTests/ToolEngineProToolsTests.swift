// swiftlint:disable function_body_length line_length
import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine pro tools")
struct ToolEngineProToolsTests {
    private func decodeCall(_ json: String) throws -> ToolCall {
        try JSONDecoder().decode(ToolCall.self, from: Data(json.utf8))
    }

    @Test("set_clip_color_curves patches channels and is preserved by set_clip_color")
    func colorCurves() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)
        let setCall = try decodeCall("""
        {
          "tool": "set_clip_color_curves",
          "expected_timeline_version": 0,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "curves": {
              "master": [{"x": 0, "y": 0}, {"x": 1, "y": 0.5}],
              "red": [{"x": 0, "y": 0}, {"x": 1, "y": 0.8}]
            }
          }
        }
        """)
        let result = engine.apply(setCall)
        #expect(result.isOK, "\(String(describing: result.error))")
        var clip = try firstVideoClip(in: engine.project)
        #expect(clip.color.curves?.master.last?.y == 0.5)
        #expect(clip.color.curves?.red.last?.y == 0.8)

        let colorCall = try decodeCall("""
        {
          "tool": "set_clip_color",
          "expected_timeline_version": 1,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "color": {"saturation": 0.5}
          }
        }
        """)
        #expect(engine.apply(colorCall).isOK)
        clip = try firstVideoClip(in: engine.project)
        #expect(clip.color.saturation == 0.5)
        #expect(clip.color.curves?.master.last?.y == 0.5)

        let clearCall = try decodeCall("""
        {
          "tool": "set_clip_color_curves",
          "expected_timeline_version": 2,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "curves": {"master": [], "red": []}
          }
        }
        """)
        #expect(engine.apply(clearCall).isOK)
        clip = try firstVideoClip(in: engine.project)
        #expect(clip.color.curves == nil)
    }

    @Test("set_clip_mask_keyframes writes and clears animated mask paths")
    func maskKeyframes() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)
        let maskID = MaskID()
        let points = """
        [{"x": 0.1, "y": 0.1}, {"x": 0.4, "y": 0.1}, {"x": 0.4, "y": 0.4}, {"x": 0.1, "y": 0.4}]
        """
        let masksCall = try decodeCall("""
        {
          "tool": "set_clip_masks",
          "expected_timeline_version": 0,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "masks": [{"id": "\(maskID.description)", "points": \(points)}]
          }
        }
        """)
        let masksResult = engine.apply(masksCall)
        #expect(masksResult.isOK, "\(String(describing: masksResult.error))")

        let keyframesCall = try decodeCall("""
        {
          "tool": "set_clip_mask_keyframes",
          "expected_timeline_version": 1,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "mask_id": "\(maskID.description)",
            "keyframes": [
              {"time": {"num": 0, "den": 1}, "points": \(points)},
              {"time": {"num": 2, "den": 1}, "points": [{"x": 0.3, "y": 0.1}, {"x": 0.6, "y": 0.1}, {"x": 0.6, "y": 0.4}, {"x": 0.3, "y": 0.4}]}
            ]
          }
        }
        """)
        let result = engine.apply(keyframesCall)
        #expect(result.isOK, "\(String(describing: result.error))")
        let clip = try firstVideoClip(in: engine.project)
        let mask = try #require(clip.masks.first)
        #expect(mask.isAnimated)
        #expect(mask.keyframes.count == 2)
        #expect(mask.keyframes.last?.points[0].x == 0.3)

        let clearCall = try decodeCall("""
        {
          "tool": "set_clip_mask_keyframes",
          "expected_timeline_version": 2,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "mask_id": "\(maskID.description)",
            "keyframes": []
          }
        }
        """)
        #expect(engine.apply(clearCall).isOK)
        #expect(try firstVideoClip(in: engine.project).masks.first?.isAnimated == false)
    }

    @Test("set_clip_secondary_grade sets and clears the HSL qualifier")
    func secondaryGrade() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)
        let setCall = try decodeCall("""
        {
          "tool": "set_clip_secondary_grade",
          "expected_timeline_version": 0,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "secondary_grade": {
              "hue_center": 0.1,
              "hue_width": 0.12,
              "saturation_low": 0.2,
              "invert": true,
              "grade": {"exposure": 0.5, "saturation": 0.5}
            }
          }
        }
        """)
        let result = engine.apply(setCall)
        #expect(result.isOK, "\(String(describing: result.error))")
        let clip = try firstVideoClip(in: engine.project)
        #expect(clip.secondaryGrade?.hueCenter == 0.1)
        #expect(clip.secondaryGrade?.invert == true)
        #expect(clip.secondaryGrade?.grade.exposure == 0.5)

        let invalidCall = try decodeCall("""
        {
          "tool": "set_clip_secondary_grade",
          "expected_timeline_version": 1,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "secondary_grade": {"hue_center": 1.5, "hue_width": 0.1}
          }
        }
        """)
        let invalid = engine.apply(invalidCall)
        #expect(invalid.isOK == false)
        #expect(invalid.error?.code == .invalidArgument)

        let clearCall = try decodeCall("""
        {
          "tool": "set_clip_secondary_grade",
          "expected_timeline_version": 1,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "secondary_grade": null
          }
        }
        """)
        #expect(engine.apply(clearCall).isOK)
        #expect(try firstVideoClip(in: engine.project).secondaryGrade == nil)
    }

    @Test("set_clip_effects replaces, appends and clears the effect chain")
    func clipEffects() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)
        let replaceCall = try decodeCall("""
        {
          "tool": "set_clip_effects",
          "expected_timeline_version": 0,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "effects": [
              {"kind": "blur", "amount": 8},
              {"kind": "vignette", "amount": 0.4}
            ]
          }
        }
        """)
        let replaced = engine.apply(replaceCall)
        #expect(replaced.isOK, "\(String(describing: replaced.error))")
        var clip = try firstVideoClip(in: engine.project)
        #expect(clip.effects.map(\.kind) == [.blur, .vignette])
        #expect(clip.effects.first?.amount == 8)

        let appendCall = try decodeCall("""
        {
          "tool": "set_clip_effects",
          "expected_timeline_version": 1,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "append": true,
            "effects": [{"kind": "glow", "amount": 10, "intensity": 1.5}]
          }
        }
        """)
        let appended = engine.apply(appendCall)
        #expect(appended.isOK, "\(String(describing: appended.error))")
        clip = try firstVideoClip(in: engine.project)
        #expect(clip.effects.map(\.kind) == [.blur, .vignette, .glow])
        #expect(clip.effects.last?.intensity == 1.5)

        let invalidCall = try decodeCall("""
        {
          "tool": "set_clip_effects",
          "expected_timeline_version": 2,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "effects": [{"kind": "vignette", "amount": 2}]
          }
        }
        """)
        let invalid = engine.apply(invalidCall)
        #expect(invalid.isOK == false)
        #expect(invalid.error?.code == .invalidArgument)
        #expect(try firstVideoClip(in: engine.project).effects.count == 3)

        let clearCall = try decodeCall("""
        {
          "tool": "set_clip_effects",
          "expected_timeline_version": 2,
          "arguments": {
            "clip_id": "\(clipID.description)",
            "effects": []
          }
        }
        """)
        #expect(engine.apply(clearCall).isOK)
        #expect(try firstVideoClip(in: engine.project).effects.isEmpty)
    }
}

// swiftlint:enable function_body_length line_length
