import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine still and text clips")
struct ToolEngineStillTests {
    @Test("insert_text_clip creates an editable text clip")
    func insertText() throws {
        var engine = ToolEngine(project: try makeProject())
        let result = apply(
            &engine,
            .insertTextClip(
                InsertTextClipArgs(
                    sequenceID: sequenceID,
                    trackID: videoTrackID,
                    destination: try time(0),
                    text: TextPatch(content: "Hello", fontSize: 0.2)
                )
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        let textClip = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.sourceKind == .text
            }
        )
        #expect(textClip.text?.content == "Hello")
        #expect(textClip.destRange.duration == (try time(3)))
    }

    @Test("insert_still_clip creates an image clip with default duration")
    func insertStill() throws {
        var engine = ToolEngine(project: try makeProject())
        let assetID = AssetID()
        let result = apply(
            &engine,
            .insertStillClip(
                InsertStillClipArgs(
                    sequenceID: sequenceID,
                    trackID: videoTrackID,
                    assetID: assetID,
                    destination: try time(0)
                )
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        let clip = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.assetID == assetID
            }
        )
        #expect(clip.sourceKind == .image)
        #expect(clip.destRange.duration == (try time(3)))
    }

    @Test("set_clip_text edits content and style")
    func editText() throws {
        var engine = ToolEngine(project: try makeProject())
        _ = apply(
            &engine,
            .insertTextClip(
                InsertTextClipArgs(
                    sequenceID: sequenceID,
                    trackID: videoTrackID,
                    destination: try time(0),
                    text: TextPatch(content: "First")
                )
            )
        )
        let clipID = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.sourceKind == .text
            }?.id
        )
        let result = apply(
            &engine,
            .setClipText(
                SetClipTextArgs(
                    clipID: clipID,
                    text: TextPatch(
                        content: "Second",
                        color: ColorRGBPatch(red: 1, green: 0, blue: 0)
                    )
                )
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        let clip = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.id == clipID
            }
        )
        #expect(clip.text?.content == "Second")
        #expect(clip.text?.color.red == 1)
    }

    @Test("invalid text is invalid_argument")
    func invalidText() throws {
        var engine = ToolEngine(project: try makeProject())
        let result = apply(
            &engine,
            .insertTextClip(
                InsertTextClipArgs(
                    sequenceID: sequenceID,
                    trackID: videoTrackID,
                    destination: try time(0),
                    text: TextPatch(content: "  ")
                )
            )
        )
        #expect(!result.isOK)
        #expect(result.error?.code == .invalidArgument)
    }

    @Test("insert_text_clip decodes and keeps rich text fields from snake_case JSON")
    func insertRichText() throws {
        var engine = ToolEngine(project: try makeProject())
        let invocation = try ToolInvocation.make(
            tool: "insert_text_clip",
            arguments: try Self.json("""
            {
              "sequence_id": "\(sequenceUUID)",
              "track_id": "\(videoTrackUUID)",
              "destination": {"num": 0, "den": 1},
              "text": {
                "content": "富文本",
                "gradient_end_color": {"red": 1, "green": 0.2, "blue": 0.1},
                "vertical_alignment": "top",
                "background_corner_radius": 1.1,
                "background_padding": 0.9,
                "shadow_color": {"red": 0, "green": 0.4, "blue": 0.8},
                "shadow_opacity": 0.7,
                "shadow_blur": 0.3,
                "shadow_offset_x": 0.12,
                "shadow_offset_y": 0.2,
                "line_spacing": 0.25,
                "kerning": 0.4
              }
            }
            """)
        )
        let result = apply(&engine, invocation)
        #expect(result.isOK, "\(String(describing: result.error))")
        let text = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.sourceKind == .text
            }?.text
        )
        #expect(text.gradientEndColor == (try ClipColorRGB(red: 1, green: 0.2, blue: 0.1)))
        #expect(text.verticalAlignment == .top)
        #expect(text.backgroundCornerRadius == 1.1)
        #expect(text.backgroundPadding == 0.9)
        #expect(text.shadowColor == (try ClipColorRGB(red: 0, green: 0.4, blue: 0.8)))
        #expect(text.shadowOpacity == 0.7)
        #expect(text.shadowBlur == 0.3)
        #expect(text.shadowOffsetX == 0.12)
        #expect(text.shadowOffsetY == 0.2)
        #expect(text.lineSpacing == 0.25)
        #expect(text.kerning == 0.4)
    }

    @Test("set_clip_text decodes and keeps rich text fields from snake_case JSON")
    func editRichText() throws {
        var engine = ToolEngine(project: try makeProject())
        let inserted = apply(
            &engine,
            .insertTextClip(
                InsertTextClipArgs(
                    sequenceID: sequenceID,
                    trackID: videoTrackID,
                    destination: try time(0),
                    text: TextPatch(content: "Plain")
                )
            )
        )
        #expect(inserted.isOK, "\(String(describing: inserted.error))")
        let clipID = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.sourceKind == .text
            }?.id
        )
        let invocation = try ToolInvocation.make(
            tool: "set_clip_text",
            arguments: try Self.json(Self.setRichTextJSON(clipID: clipID))
        )
        let result = apply(&engine, invocation)
        #expect(result.isOK, "\(String(describing: result.error))")
        let text = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.id == clipID
            }?.text
        )
        #expect(text.content == "Updated")
        #expect(text.verticalAlignment == .bottom)
        #expect(text.gradientEndColor == (try ClipColorRGB(red: 0.1, green: 0.2, blue: 0.9)))
        #expect(text.backgroundCornerRadius == 0.5)
        #expect(text.backgroundPadding == 0.7)
        #expect(text.shadowColor == (try ClipColorRGB(red: 0.2, green: 0.3, blue: 0.4)))
        #expect(text.shadowOpacity == 0.6)
        #expect(text.shadowBlur == 0.4)
        #expect(text.shadowOffsetX == -0.1)
        #expect(text.shadowOffsetY == 0.15)
        #expect(text.lineSpacing == 0.3)
        #expect(text.kerning == 0.25)
    }

    @Test("out-of-range rich text fields are invalid_argument")
    func invalidRichText() throws {
        var engine = ToolEngine(project: try makeProject())
        let result = apply(
            &engine,
            .insertTextClip(
                InsertTextClipArgs(
                    sequenceID: sequenceID,
                    trackID: videoTrackID,
                    destination: try time(0),
                    text: TextPatch(content: "Bad", kerning: 2)
                )
            )
        )
        #expect(!result.isOK)
        #expect(result.error?.code == .invalidArgument)
    }

    private static func setRichTextJSON(clipID: ClipID) -> String {
        """
        {
          "clip_id": "\(clipID.rawValue.uuidString)",
          "text": {
            "content": "Updated",
            "alignment": "left",
            "gradient_end_color": {"red": 0.1, "green": 0.2, "blue": 0.9},
            "vertical_alignment": "bottom",
            "background_corner_radius": 0.5,
            "background_padding": 0.7,
            "shadow_color": {"red": 0.2, "green": 0.3, "blue": 0.4},
            "shadow_opacity": 0.6,
            "shadow_blur": 0.4,
            "shadow_offset_x": -0.1,
            "shadow_offset_y": 0.15,
            "line_spacing": 0.3,
            "kerning": 0.25
          }
        }
        """
    }

    private static func json(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }

    private func apply(
        _ engine: inout ToolEngine,
        _ invocation: ToolInvocation
    ) -> ToolResult {
        engine.apply(
            ToolCall(
                invocation: invocation,
                expectedTimelineVersion: engine.timelineVersion
            )
        )
    }
}
