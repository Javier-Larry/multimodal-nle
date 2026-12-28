import AutoEdit
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct SwarmAgentModelTests {
    private var provider: LLMProviderSettings {
        LLMProviderSettings(
            kind: .deepseek,
            model: LLMProviderKind.deepseek.defaultModel,
            baseURL: LLMProviderKind.deepseek.defaultBaseURL,
            includeImages: false
        )
    }

    private func isolatedDefaults() throws -> UserDefaults {
        let name = "SwarmAgentModelTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("agent refuses to run without a prompt, DeepSeek connection or key")
    func runValidation() async throws {
        let model = TimelineDemoModel()
        model.runAgent(
            instruction: "   ",
            provider: provider,
            apiKey: "sk-test",
            allowNetwork: false
        )
        #expect(model.agentRunTask == nil)
        #expect(model.assistantMessages.count == 1)

        model.runAgent(
            instruction: "剪短一点",
            provider: LLMProviderSettings(kind: .local),
            apiKey: "sk-test",
            allowNetwork: false
        )
        #expect(model.agentError?.contains("DeepSeek") == true)
        #expect(model.agentRunTask == nil)
        #expect(model.assistantMessages.count == 1)

        model.agentError = nil
        model.runAgent(
            instruction: "剪短一点",
            provider: provider,
            apiKey: "  ",
            allowNetwork: false
        )
        #expect(model.agentError?.contains("API key") == true)
        #expect(model.agentRunTask == nil)
    }

    @Test("a completed run stays a candidate until applied, then is undoable and recorded")
    func runApplyUndo() async throws {
        let model = TimelineDemoModel()
        model.agentRunHistoryStore = AgentRunHistoryStore(defaults: try isolatedDefaults())
        model.agentRunHistory = []
        model.agentRuntimeFactory = {
            SwarmEditAgent(
                scriptedSteps: [
                    SwarmAgentScriptedStep(text: "已经按你的要求检查过素材了。")
                ]
            )
        }
        let before = model.project
        model.runAgent(
            instruction: "先看看素材",
            provider: provider,
            apiKey: "sk-test",
            allowNetwork: false
        )
        await model.agentRunTask?.value
        #expect(model.agentError == nil)
        let outcome = try #require(model.agentOutcome)
        #expect(outcome.prompt == "先看看素材")
        #expect(outcome.steps == 1)
        #expect(model.assistantMessages.last?.text.contains("检查过素材") == true)
        #expect(model.project == before)
        #expect(model.agentRunHistory.isEmpty)
        #expect(model.isAgentRunning == false)

        model.applyAgentOutcome(view: true)
        #expect(model.agentOutcome == nil)
        #expect(model.page == .edit)
        #expect(model.agentRunHistory.count == 1)
        #expect(model.agentRunHistory.first?.prompt == "先看看素材")
        #expect(model.agentRunHistory.first?.sequenceID == outcome.sequenceID)
        #expect(model.agentRunHistoryStore.load().count == 1)

        model.undo()
        #expect(model.project == before)

        model.applyAgentRunRecord(try #require(model.agentRunHistory.first))
        #expect(model.page == .edit)
        #expect(model.agentRunHistory.count == 1)

        let recordID = try #require(model.agentRunHistory.first?.id)
        model.deleteAgentRunRecord(recordID)
        #expect(model.agentRunHistory.isEmpty)
        #expect(model.agentRunHistoryStore.load().isEmpty)
    }

    @Test("discarding a candidate leaves the timeline and history untouched")
    func discardCandidate() async throws {
        let model = TimelineDemoModel()
        model.agentRunHistoryStore = AgentRunHistoryStore(defaults: try isolatedDefaults())
        model.agentRunHistory = []
        model.agentRuntimeFactory = {
            SwarmEditAgent(scriptedSteps: [SwarmAgentScriptedStep(text: "完成")])
        }
        let before = model.project
        model.runAgent(
            instruction: "剪短一点",
            provider: provider,
            apiKey: "sk-test",
            allowNetwork: false
        )
        await model.agentRunTask?.value
        model.discardAgentOutcome()
        #expect(model.agentOutcome == nil)
        #expect(model.project == before)
        #expect(model.agentRunHistory.isEmpty)
        #expect(model.canUndo == false || model.project == before)
    }

    @Test("stored history survives a fresh store instance")
    func historyPersistence() throws {
        let defaults = try isolatedDefaults()
        let store = AgentRunHistoryStore(defaults: defaults)
        let model = TimelineDemoModel()
        let plan = model.project
        let sequenceID = try #require(plan.sequences.first?.id)
        let record = AgentRunRecord(
            prompt: "海洋排序",
            title: "海洋",
            summary: "已排序",
            sequenceID: sequenceID,
            timelineVersion: 1,
            gatePassed: true,
            findingCount: 0,
            project: plan
        )
        store.save([record])
        let loaded = AgentRunHistoryStore(defaults: defaults).load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.prompt == "海洋排序")
        #expect(loaded.first?.project == plan)
    }

    private func waitUntil<T>(
        _ probe: @MainActor () -> T?
    ) async -> T? {
        for _ in 0..<400 {
            if let value = probe() { return value }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return nil
    }

    @Test("ask_user blocks on a question card and resumes with the chosen answer")
    func questionCard() async throws {
        let model = TimelineDemoModel()
        model.agentRunHistoryStore = AgentRunHistoryStore(defaults: try isolatedDefaults())
        model.agentRunHistory = []
        model.agentRuntimeFactory = {
            SwarmEditAgent(
                scriptedSteps: [
                    SwarmAgentScriptedStep(
                        toolCalls: [
                            SwarmAgentScriptedToolCall(
                                name: "ask_user",
                                arguments: [
                                    "prompt": .string("成片想要多长？"),
                                    "options": .array([
                                        .string("15 秒"),
                                        .string("30 秒")
                                    ])
                                ]
                            )
                        ]
                    ),
                    SwarmAgentScriptedStep(text: "好的，按 30 秒处理。")
                ]
            )
        }
        model.runAgent(
            instruction: "剪一条海洋主题短片",
            provider: provider,
            apiKey: "sk-test",
            allowNetwork: false
        )
        let question = try #require(
            await waitUntil { model.agentQuestion }
        )
        #expect(question.prompt == "成片想要多长？")
        #expect(question.options == ["15 秒", "30 秒"])
        #expect(model.agentOrbActivity == .asking)
        model.answerAgentQuestion("30 秒")
        await model.agentRunTask?.value
        #expect(model.agentError == nil)
        #expect(model.agentOutcome != nil)
        #expect(model.agentQuestion == nil)
        #expect(model.isAgentRunning == false)
        #expect(model.assistantMessages.last?.text.contains("30 秒") == true)
    }

    @Test("stopping a run waiting on a question cancels it without applying a result")
    func cancelWhileAsking() async throws {
        let model = TimelineDemoModel()
        model.agentRunHistoryStore = AgentRunHistoryStore(defaults: try isolatedDefaults())
        model.agentRunHistory = []
        model.agentRuntimeFactory = {
            SwarmEditAgent(
                scriptedSteps: [
                    SwarmAgentScriptedStep(
                        toolCalls: [
                            SwarmAgentScriptedToolCall(
                                name: "ask_user",
                                arguments: ["prompt": .string("继续吗？")]
                            )
                        ]
                    ),
                    SwarmAgentScriptedStep(text: "迟到的结果")
                ]
            )
        }
        let before = model.project
        model.runAgent(
            instruction: "剪一条短片",
            provider: provider,
            apiKey: "sk-test",
            allowNetwork: false
        )
        #expect(await waitUntil { model.agentQuestion } != nil)
        model.cancelAgentRun()
        #expect(model.agentQuestion == nil)
        #expect(model.isAgentRunning == false)
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(model.agentOutcome == nil)
        #expect(model.project == before)
        #expect(model.agentError == nil)
        #expect(model.assistantMessages.last?.text.contains("已停止") == true)
    }
}
