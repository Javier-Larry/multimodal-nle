import Foundation
import Testing
import TimelineCore
@testable import EditTools

func firstVideoClip(in project: Project) throws -> Clip {
    try #require(
        project.sequences.first?
            .tracks.first { $0.id == videoTrackID }?
            .clips.first
    )
}

func adjacentProject() throws -> Project {
    let first = try Clip(
        assetID: assetID,
        sourceRange: range(100, 110),
        destRange: range(0, 10)
    )
    let second = try Clip(
        assetID: assetID,
        sourceRange: range(200, 210),
        destRange: range(10, 20)
    )
    let track = try Track(
        id: videoTrackID,
        kind: .video,
        clips: [first, second]
    )
    let sequence = try Sequence(
        id: sequenceID,
        name: "Adjacent",
        tracks: [track]
    )
    return try Project(frameRate: time(24), sequences: [sequence])
}

func apply(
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
