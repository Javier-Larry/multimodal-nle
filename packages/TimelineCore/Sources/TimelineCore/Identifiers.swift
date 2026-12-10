import Foundation

/// Stable identity for a media asset.
public struct AssetID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue.uuidString.lowercased()
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try UUIDCoding.decode(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try UUIDCoding.encode(rawValue, to: encoder)
    }
}

/// Stable identity for a sequence.
public struct SequenceID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue.uuidString.lowercased()
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try UUIDCoding.decode(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try UUIDCoding.encode(rawValue, to: encoder)
    }
}

/// Stable identity for a track.
public struct TrackID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue.uuidString.lowercased()
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try UUIDCoding.decode(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try UUIDCoding.encode(rawValue, to: encoder)
    }
}

/// Stable identity for a clip.
public struct ClipID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue.uuidString.lowercased()
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try UUIDCoding.decode(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try UUIDCoding.encode(rawValue, to: encoder)
    }
}

/// Stable identity for a mask attached to a clip.
public struct MaskID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue.uuidString.lowercased()
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try UUIDCoding.decode(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try UUIDCoding.encode(rawValue, to: encoder)
    }
}

/// Stable identity for a marker.
public struct MarkerID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue.uuidString.lowercased()
    }

    public init(from decoder: Decoder) throws {
        self.rawValue = try UUIDCoding.decode(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try UUIDCoding.encode(rawValue, to: encoder)
    }
}

private enum UUIDCoding {
    static func decode(from decoder: Decoder) throws -> UUID {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let uuid = UUID(uuidString: string) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected a UUID string."
            )
        }
        return uuid
    }

    static func encode(_ uuid: UUID, to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(uuid.uuidString.lowercased())
    }
}
