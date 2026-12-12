import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import TimelineCore
@testable import RenderPipeline

func planTime(_ seconds: Int64) throws -> RationalTime {
    try RationalTime(num: seconds, den: 1)
}

func planSpan(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: try planTime(start), end: try planTime(end))
}

func planVideoClip(
    assetID: AssetID,
    source: TimeRange,
    dest: TimeRange
) throws -> Clip {
    try Clip(assetID: assetID, sourceRange: source, destRange: dest)
}

func planNestedClip(
    childID: SequenceID,
    source: TimeRange,
    dest: TimeRange,
    audioMode: ClipAudioMode = .embedded
) throws -> Clip {
    try Clip(
        assetID: AssetID(),
        sourceKind: .sequence,
        nestedSequenceID: childID,
        sourceRange: source,
        destRange: dest,
        audioMode: audioMode
    )
}

func planProject(
    parent: Sequence,
    child: Sequence
) throws -> Project {
    try Project(
        frameRate: RationalTime(num: 10, den: 1),
        sequences: [parent, child]
    )
}
