import EditTools
import Foundation
import TimelineCore
import Testing
@testable import AutoEdit

@Suite("Edit agent")
struct EditAgentTests {
    @Test("applies one atomic plan and summarises the edit")
    func appliesPlan() throws {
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
            scriptedFinal("Removed the second shot.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest("remove the second shot", fixture: fixture)
        )
        #expect(outcome.timelineVersion == 1)
        #expect(outcome.summary == "Removed the second shot.")
        #expect(outcome.usage.totalTokens == 24)
        #expect(outcome.steps.count == 2)
        #expect(outcome.steps[0].toolResult?.isOK == true)
        let sequence = try #require(outcome.project.sequences.first)
        #expect(sequence.tracks[0].clips.count == 1)
        #expect(outcome.findings.isEmpty)
        let system = try #require(conversation.requests.first?.first?.content)
        #expect(system.contains("ripple_delete"))
        #expect(system.contains("never send it"))
    }

    @Test("an invalid cue goes back to the model and does not bump the version")
    func invalidCueRepair() throws {
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_1",
                    "ripple_delete",
                    .object([
                        "sequence_id": .string("seq"),
                        "track_id": .string("v1"),
                        "range": .object(["cue": .string("s9")])
                    ])
                )
            ]),
            scriptedFinal("Could not find that shot.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest("remove it", fixture: fixture)
        )
        #expect(outcome.timelineVersion == 0)
        #expect(outcome.didReachLimit == false)
        #expect(outcome.steps.count == 2)
        let toolMessage = try #require(
            conversation.requests.last?.last { $0.role == .tool }
        )
        #expect(toolMessage.content?.contains("invalid_argument") == true)
        #expect(toolMessage.toolCallID == "call_1")
    }

    @Test("a failing call rolls back the whole plan")
    func atomicRollback() throws {
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_1",
                    "add_marker",
                    .object([
                        "sequence_id": .string("seq"),
                        "time": .object(["num": .integer(0), "den": .integer(30)]),
                        "name": .string("start")
                    ])
                ),
                scriptedToolCall(
                    "call_2",
                    "remove_track",
                    .object([
                        "sequence_id": .string("seq"),
                        "track_id": .string("v1")
                    ])
                )
            ]),
            scriptedFinal("The track is not empty.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest("mark and remove", fixture: fixture)
        )
        #expect(outcome.timelineVersion == 0)
        #expect(outcome.project.sequences[0].markers.isEmpty)
        #expect(outcome.project.sequences[0].tracks.count == 1)
        let toolMessages = conversation.requests.last?.filter { $0.role == .tool } ?? []
        #expect(toolMessages.count == 2)
        #expect(
            toolMessages.allSatisfy {
                $0.content?.contains("invariant_violation") == true
            }
        )
    }

    @Test("a session keeps context for follow-up instructions")
    func multiTurnSession() throws {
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
            scriptedFinal("Removed the shot."),
            scriptedTurn([
                scriptedToolCall(
                    "call_2",
                    "add_marker",
                    .object([
                        "sequence_id": .string("seq"),
                        "time": .object(["num": .integer(0), "den": .integer(30)]),
                        "name": .string("opening")
                    ])
                )
            ]),
            scriptedFinal("Added the marker.")
        ])
        let session = EditAgentSession(
            request: agentRequest("remove the second shot", fixture: fixture),
            conversation: conversation
        )
        let first = try session.send("remove the second shot")
        #expect(first.timelineVersion == 1)
        let second = try session.send("mark the opening")
        #expect(second.timelineVersion == 2)
        #expect(second.summary == "Added the marker.")
        #expect(second.project.sequences[0].markers.count == 1)
        let users = conversation.requests.last?.filter { $0.role == .user } ?? []
        #expect(users.count == 2)
        #expect(users[1].content?.contains("mark the opening") == true)
    }

    @Test("transcript pauses and words per minute are part of the digest")
    func mediaUnderstanding() throws {
        let analysis = SemanticAnalysis(
            assetID: "asset-1",
            path: "/tmp/talk.mov",
            duration: 12,
            transcript: [
                SemanticTranscriptSegment(
                    start: 1,
                    end: 4,
                    text: "第一句话",
                    words: []
                ),
                SemanticTranscriptSegment(
                    start: 5,
                    end: 8,
                    text: "第二句话",
                    words: []
                )
            ],
            scenes: [SemanticScene(index: 0, start: 0, end: 6)],
            embeddedScenes: 1,
            whisperModel: "small",
            embedModel: "clip"
        )
        let asset = AgentAsset(
            id: AssetID(),
            url: URL(fileURLWithPath: "/tmp/talk.mov"),
            label: "talk.mov",
            durationSeconds: 12,
            analysis: analysis,
            facts: AssetFacts(
                width: 1920,
                height: 1080,
                frameRate: 30,
                hasAudio: true,
                durationSeconds: 12
            )
        )
        let digest = MediaUnderstanding.digest(asset)
        #expect(digest.speechLines.count == 2)
        #expect(digest.silences.count == 3)
        #expect(digest.silences[1].startSeconds == 4)
        #expect(digest.silences[1].endSeconds == 5)
        #expect(digest.wordsPerMinute > 0)
        #expect(digest.flags.isEmpty)
        let prompt = MediaUnderstanding.promptDigest([digest])
        #expect(prompt.contains("pauses: 0.00–1.00"))
        #expect(prompt.contains("第一句话"))
    }

    @Test("spoken units count CJK characters and Latin words")
    func spokenUnits() {
        #expect(MediaUnderstanding.spokenUnits("你好世界") == 4)
        #expect(MediaUnderstanding.spokenUnits("hello world") == 2)
        #expect(MediaUnderstanding.spokenUnits("用 iPhone 拍") == 3)
    }
}

@Suite("Agent self review")
struct AgentSelfReviewTests {
    @Test("findings go back to the model and a fix clears them")
    func reviewFixesFindings() throws {
        let fixture = try makeAgentTextFixture()
        let conversation = ScriptedConversation([
            scriptedFinal("Done."),
            scriptedTurn([
                scriptedToolCall(
                    "call_fix",
                    "set_clip_text",
                    .object([
                        "clip_id": .string("c2"),
                        "text": .object(["content": .string("短标题")])
                    ])
                )
            ]),
            scriptedFinal("Shortened the title.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest("add a title", fixture: fixture)
        )
        #expect(outcome.reviewRounds == 1)
        #expect(outcome.findings.isEmpty)
        #expect(outcome.summary == "Shortened the title.")
        let reviewPrompt = conversation.requests[2]
            .last { $0.role == .user }?.content ?? ""
        #expect(reviewPrompt.contains("text_reading_speed"))
        #expect(reviewPrompt.contains("Do not invent assets"))
    }

    @Test("review rounds are bounded when the model does not fix anything")
    func boundedReview() throws {
        let fixture = try makeAgentTextFixture()
        let conversation = ScriptedConversation([
            scriptedFinal("Done."),
            scriptedFinal("I cannot fix that.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest("add a title", fixture: fixture)
        )
        #expect(outcome.reviewRounds == 1)
        #expect(!outcome.findings.isEmpty)
        #expect(conversation.requests.count == 2)
    }
}
