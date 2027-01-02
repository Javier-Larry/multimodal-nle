import AutoEdit
import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Handles one request from the bundled `nle-mcp` helper. Timeline tools
    /// run against the live project through `EditTools.ToolEngine`; a mutating
    /// call becomes one ordinary undoable edit.
    func handleToolBridge(_ data: Data) -> Data {
        let handled = NLEToolBridge.handle(
            data,
            project: project,
            timelineVersion: bridgeTimelineVersion,
            sequenceID: sequenceID
        )
        if let outcome = handled.outcome {
            applyBridgeOutcome(outcome)
        }
        return NLEToolBridge.responseData(handled.response)
    }

    private func applyBridgeOutcome(_ outcome: NLEToolExecutionOutcome) {
        guard outcome.mutated else {
            bridgeTimelineVersion = outcome.timelineVersion
            return
        }
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        undoStack.append(snapshot)
        redoStack.removeAll()
        project = outcome.project
        bridgeTimelineVersion = outcome.timelineVersion
        syncHistoryAvailability()
        if let target = project.sequences.first(where: { $0.id == sequenceID })
            ?? project.sequences.first {
            activate(target)
        }
        succeed("AI 已更新时间线；可在剪辑页查看，用撤销还原。")
    }
}
