import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine text frame fractions")
struct ToolEngineTextMaxFractionTests {
    @Test("insert_text_clip decodes max frame fractions from snake_case JSON")
    func insert() throws {
        var engine = ToolEngine(project: try makeProject())
        let result = apply(
            &engine,
            try ToolInvocation.make(
                tool: "insert_text_clip",
                arguments: try Self.json("""
                {
                  "sequence_id": "\(sequenceUUID)",
                  "track_id": "\(videoTrackUUID)",
                  "destination": {"num": 0, "den": 1},
                  "text": {
                    "content": "限幅",
                    "max_width_fraction": 0.7,
                    "max_height_fraction": 0.5
                  }
                }
                """)
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        let text = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.sourceKind == .text
            }?.text
        )
        #expect(text.maxWidthFraction == 0.7)
        #expect(text.maxHeightFraction == 0.5)
    }

    @Test("set_clip_text decodes max frame fractions from snake_case JSON")
    func edit() throws {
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
        let result = apply(
            &engine,
            try ToolInvocation.make(
                tool: "set_clip_text",
                arguments: try Self.json("""
                {
                  "clip_id": "\(clipID.rawValue.uuidString)",
                  "text": {
                    "content": "Updated",
                    "max_width_fraction": 0.65,
                    "max_height_fraction": 0.45
                  }
                }
                """)
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        let text = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first {
                $0.id == clipID
            }?.text
        )
        #expect(text.maxWidthFraction == 0.65)
        #expect(text.maxHeightFraction == 0.45)
    }

    @Test("insert_text_clip rejects out-of-range max frame fractions")
    func insertRejectsInvalidMaxFractions() throws {
        var engine = ToolEngine(project: try makeProject())
        for field in ["max_width_fraction", "max_height_fraction"] {
            for value in ["0", "-0.2", "0.04", "1.01"] {
                let result = apply(
                    &engine,
                    try ToolInvocation.make(
                        tool: "insert_text_clip",
                        arguments: try Self.json("""
                        {
                          "sequence_id": "\(sequenceUUID)",
                          "track_id": "\(videoTrackUUID)",
                          "destination": {"num": 0, "den": 1},
                          "text": {"content": "Bad", "\(field)": \(value)}
                        }
                        """)
                    )
                )
                #expect(!result.isOK, "\(field) = \(value) should fail")
                #expect(result.error?.code == .invalidArgument)
            }
        }
    }

    @Test("set_clip_text rejects out-of-range max frame fractions")
    func setRejectsInvalidMaxFractions() throws {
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
        let setResult = apply(
            &engine,
            try ToolInvocation.make(
                tool: "set_clip_text",
                arguments: try Self.json("""
                {
                  "clip_id": "\(clipID.rawValue.uuidString)",
                  "text": {"content": "Bad", "max_height_fraction": 1.5}
                }
                """)
            )
        )
        #expect(!setResult.isOK)
        #expect(setResult.error?.code == .invalidArgument)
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
