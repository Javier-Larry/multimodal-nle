import RenderPipeline
import SwiftUI
import TimelineCore

public struct RootView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 12) {
            Text("Multimodal NLE")
                .font(.largeTitle)
            Text("Scaffold only — the timeline core is not implemented yet.")
                .foregroundStyle(.secondary)
            Text("TimelineCore \(TimelineCore.version) · RenderPipeline \(RenderPipeline.version)")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(minWidth: 800, minHeight: 500)
        .padding()
    }
}
