import Foundation

/// One bounded frame effect attached to a clip. The kind and parameters are
/// plain data so they can live in `.mnle`, undo snapshots and typed tools.
public struct ClipEffect: Hashable, Sendable, Codable, Identifiable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case blur
        case sharpen
        case glow
        case vignette
        case grain
        case pixelate
        case halftone
        case edgeDetect = "edge_detect"
        case chromaticAberration = "chromatic_aberration"

        public var amountRange: ClosedRange<Double> {
            switch self {
            case .blur: 0...64
            case .sharpen: 0...4
            case .glow: 0...32
            case .vignette: 0...1
            case .grain: 0...1
            case .pixelate: 1...64
            case .halftone: 2...64
            case .edgeDetect: 0...1
            case .chromaticAberration: 0...32
            }
        }
    }

    public let id: UUID
    public let kind: Kind
    /// Primary parameter: radius, amount, strength, or cell size depending on `kind`.
    public let amount: Double
    /// Glow intensity; ignored by other kinds.
    public let intensity: Double
    /// Halftone cell angle in degrees; ignored by other kinds.
    public let angle: Double
    /// Grain seed; ignored by other kinds.
    public let seed: Int

    public init(
        id: UUID = UUID(),
        kind: Kind,
        amount: Double,
        intensity: Double = 1,
        angle: Double = 45,
        seed: Int = 1
    ) throws(TimelineModelError) {
        guard Self.isValid(
            kind: kind,
            amount: amount,
            intensity: intensity,
            angle: angle,
            seed: seed
        ) else {
            throw .invalidEffect
        }
        self.id = id
        self.kind = kind
        self.amount = amount
        self.intensity = intensity
        self.angle = angle
        self.seed = seed
    }

    public var isValid: Bool {
        Self.isValid(
            kind: kind,
            amount: amount,
            intensity: intensity,
            angle: angle,
            seed: seed
        )
    }

    private static func isValid(
        kind: Kind,
        amount: Double,
        intensity: Double,
        angle: Double,
        seed: Int
    ) -> Bool {
        amount.isFinite
            && kind.amountRange.contains(amount)
            && intensity.isFinite
            && (0...4).contains(intensity)
            && angle.isFinite
            && (0...360).contains(angle)
            && (0...100_000).contains(seed)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case amount
        case intensity
        case angle
        case seed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: container.decode(UUID.self, forKey: .id),
                kind: container.decode(Kind.self, forKey: .kind),
                amount: container.decode(Double.self, forKey: .amount),
                intensity: container.decodeIfPresent(Double.self, forKey: .intensity) ?? 1,
                angle: container.decodeIfPresent(Double.self, forKey: .angle) ?? 45,
                seed: container.decodeIfPresent(Int.self, forKey: .seed) ?? 1
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .amount,
                in: container,
                debugDescription: "Invalid clip effect: \(error)"
            )
        }
    }
}
