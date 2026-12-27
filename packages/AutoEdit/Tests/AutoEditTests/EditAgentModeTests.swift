import EditTools
import Foundation
import TimelineCore
import Testing
@testable import AutoEdit

@Suite("Edit agent modes")
struct EditAgentModeTests {
    @Test("plan mode exposes only read-only tools and leaves the timeline unchanged")
    func planModeIsReadOnly() throws {
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([
            scriptedFinal("1. 删除第二个镜头，保留第一个镜头。")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest("怎么删掉第二个镜头？", fixture: fixture, mode: .plan)
        )

        #expect(outcome.timelineVersion == 0)
        #expect(outcome.project.sequences[0].tracks[0].clips.count == 2)
        #expect(outcome.summary.contains("第二个镜头"))
        #expect(conversation.toolNames.first == ["get_timeline"])
        let system = try #require(conversation.requests.first?.first?.content)
        #expect(system.contains("PLAN MODE"))
        #expect(!system.contains("- ripple_delete:"))
    }

    @Test("plan mode refuses a mutating call without changing the timeline")
    func planModeRejectsMutation() throws {
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_1",
                    "ripple_delete",
                    .object([
                        "sequence_id": .string("seq"),
                        "track_id": .string("v1"),
                        "range": .object(["cue": .string("s2")])
                    ])
                )
            ]),
            scriptedFinal("1. 用 ripple_delete 删除 s2。")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest("删掉 s2", fixture: fixture, mode: .plan)
        )

        #expect(outcome.timelineVersion == 0)
        #expect(outcome.project.sequences[0].tracks[0].clips.count == 2)
        let tool = try #require(conversation.requests.last?.last { $0.role == .tool })
        #expect(tool.content?.contains("Plan mode is read-only") == true)
        #expect(tool.toolCallID == "call_1")
        #expect(outcome.steps.count == 2)
    }

    @Test("old tool results are compacted before the next model turn")
    func contextCompaction() throws {
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([
            scriptedTurn([scriptedToolCall("call_1", "get_timeline", .object([:]))]),
            scriptedTurn([scriptedToolCall("call_2", "get_timeline", .object([:]))]),
            scriptedFinal("Read both snapshots.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest(
                "inspect twice",
                fixture: fixture,
                contextCharacterBudget: 600
            )
        )

        #expect(outcome.timelineVersion == 0)
        #expect(outcome.contextCompactions > 0)
        #expect(outcome.contextCharactersSaved > 0)
        let finalRequest = try #require(conversation.requests.last)
        let firstTool = try #require(
            finalRequest.first { $0.role == .tool && $0.toolCallID == "call_1" }
        )
        #expect(firstTool.content?.contains("\"compressed\":true") == true)
        #expect(firstTool.content?.contains("originalCharacters") == true)
        let lastTool = try #require(
            finalRequest.last { $0.role == .tool && $0.toolCallID == "call_2" }
        )
        #expect(lastTool.content?.contains("\"compressed\":true") != true)
    }

    @Test("only cut mode edits the target clip and leaves its neighbour untouched")
    func onlyCutAllowsTarget() throws {
        let fixture = try makeAgentProject()
        let before = fixture.project.sequences[0].tracks[0].clips
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_1",
                    "set_clip_color",
                    .object([
                        "clip_id": .string("c1"),
                        "color": .object(["saturation": .number(0.5)])
                    ])
                )
            ]),
            scriptedFinal("Desaturated only the target clip.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest(
                "desaturate this clip",
                fixture: fixture,
                mode: .onlyCut,
                targetClipID: fixture.firstClipID
            )
        )

        #expect(outcome.timelineVersion == 1)
        let after = outcome.project.sequences[0].tracks[0].clips
        #expect(after.count == before.count)
        #expect(after[0].color.saturation == 0.5)
        #expect(after[1] == before[1])
        let exposed = try #require(conversation.toolNames.first)
        #expect(exposed.contains("set_clip_color"))
        #expect(!exposed.contains("split_clip"))
        #expect(!exposed.contains("ripple_delete"))
        let system = try #require(conversation.requests.first?.first?.content)
        #expect(system.contains("ONLY CUT MODE"))
        #expect(system.contains(fixture.firstClipID.description))
    }

    @Test("only cut mode rejects a tool call that targets another clip")
    func onlyCutRejectsOtherClip() throws {
        let fixture = try makeAgentProject()
        let before = fixture.project.sequences[0].tracks[0].clips
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_1",
                    "set_clip_color",
                    .object([
                        "clip_id": .string("c2"),
                        "color": .object(["saturation": .number(0.5)])
                    ])
                )
            ]),
            scriptedFinal("Could not edit the other clip.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest(
                "desaturate the other clip",
                fixture: fixture,
                mode: .onlyCut,
                targetClipID: fixture.firstClipID
            )
        )

        #expect(outcome.timelineVersion == 0)
        #expect(outcome.project.sequences[0].tracks[0].clips == before)
        let tool = try #require(
            conversation.requests.last?.last { $0.role == .tool }
        )
        #expect(tool.content?.contains("Only Cut mode") == true)
    }

    @Test("only cut mode rejects clip creation and ripple tools")
    func onlyCutRejectsStructuralTool() throws {
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_1",
                    "ripple_delete",
                    .object([
                        "sequence_id": .string("seq"),
                        "track_id": .string("v1"),
                        "range": .object(["cue": .string("s1")])
                    ])
                )
            ]),
            scriptedFinal("That operation is outside Only Cut mode.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest(
                "delete this clip",
                fixture: fixture,
                mode: .onlyCut,
                targetClipID: fixture.firstClipID
            )
        )
        #expect(outcome.timelineVersion == 0)
        #expect(outcome.project.sequences[0].tracks[0].clips.count == 2)
    }

    @Test("only cut mode requires a valid target clip before calling the model")
    func onlyCutRequiresTarget() throws {
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([])
        do {
            _ = try EditAgent(conversation: conversation).run(
                agentRequest("trim this", fixture: fixture, mode: .onlyCut)
            )
            Issue.record("Only Cut mode should reject a missing target")
        } catch let error as ToolError {
            #expect(error.code == .invalidArgument)
            #expect(error.message.contains("target clip"))
        }
        #expect(conversation.requests.isEmpty)
    }
}
