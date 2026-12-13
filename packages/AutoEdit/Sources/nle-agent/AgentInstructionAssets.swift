import AutoEdit
import Foundation
import RenderPipeline
import TimelineCore

extension AgentInstructionRunner {
    /// Rebuilds the model-facing asset table from the project document. Facts
    /// are best-effort: a missing or unreadable file should not stop the edit,
    /// because the timeline engine still validates every range.
    @MainActor
    static func makeAssets(
        loaded: LoadedProjectDocument
    ) async -> [AgentAsset] {
        var assets: [AgentAsset] = []
        let references = loaded.document.assets.sorted {
            $0.displayName < $1.displayName
        }
        for reference in references {
            guard let url = loaded.assets[reference.id] else { continue }
            let facts = try? await AssetPerceptionProbe.inspect(url: url)
            let seconds = reference.duration.map {
                Double($0.num) / Double($0.den)
            } ?? facts?.durationSeconds ?? 10
            assets.append(
                AgentAsset(
                    id: reference.id,
                    url: url,
                    label: reference.displayName,
                    durationSeconds: max(0.1, seconds),
                    facts: facts
                )
            )
        }
        return assets
    }
}
