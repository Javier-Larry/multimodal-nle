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
