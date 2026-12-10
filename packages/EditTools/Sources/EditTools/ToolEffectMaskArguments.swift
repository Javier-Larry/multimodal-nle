// Mask vertices use the conventional x/y pair; longer names hurt clarity.
// swiftlint:disable identifier_name

import Foundation
import TimelineCore

public struct MaskPointPatch: Codable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    func model() throws -> MaskPoint {
        try MaskPoint(x: x, y: y)
    }
}

public struct MaskPatch: Codable, Sendable {
    public let id: MaskID?
    public let points: [MaskPointPatch]
    public let feather: Double?
    public let isInverted: Bool?

    public init(
        id: MaskID? = nil,
        points: [MaskPointPatch],
        feather: Double? = nil,
        isInverted: Bool? = nil
    ) {
        self.id = id
        self.points = points
        self.feather = feather
        self.isInverted = isInverted
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case points
        case feather
        case isInverted = "is_inverted"
    }

    func model() throws -> ClipMask {
        try ClipMask(
            id: id ?? MaskID(),
            points: try points.map { try $0.model() },
            feather: feather ?? 0,
            isInverted: isInverted ?? false
        )
    }
}

// swiftlint:enable identifier_name
