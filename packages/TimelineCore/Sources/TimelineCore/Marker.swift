import Foundation

/// Marker color used for grouping and visual scanning.
public enum MarkerColor: String, Hashable, Sendable, Codable, CaseIterable {
    case blue
    case green
    case orange
    case red
    case purple
}

/// A named point on a sequence timeline.
///
/// Markers are metadata only: they never affect clip layout or playback. They
/// are attached to a `Sequence` so an editor can annotate beats, notes, or
/// review feedback without touching the edit.
public struct Marker: Hashable, Sendable, Codable, Identifiable {
    public let id: MarkerID
    public let time: RationalTime
    public let name: String
    public let color: MarkerColor

    public init(
        id: MarkerID = MarkerID(),
        time: RationalTime,
        name: String = "",
        color: MarkerColor = .orange
    ) {
        self.id = id
        self.time = time
        self.name = name
        self.color = color
    }
}
