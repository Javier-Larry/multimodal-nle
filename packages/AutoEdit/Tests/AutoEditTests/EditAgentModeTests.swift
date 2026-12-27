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
}
