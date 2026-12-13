import Foundation

/// An RGB triplet used by lift/gamma/gain. Lift is neutral at 0, gamma and
/// gain at 1; the enclosing grade applies the tighter per-field ranges.
public struct ColorGradeRGB: Hashable, Sendable, Codable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public static let zero = ColorGradeRGB(unchecked: 0, green: 0, blue: 0)
    public static let one = ColorGradeRGB(unchecked: 1, green: 1, blue: 1)

    public init(
        red: Double = 0,
        green: Double = 0,
        blue: Double = 0
    ) throws(TimelineModelError) {
        guard
            red.isFinite, green.isFinite, blue.isFinite,
            (-1...4).contains(red),
            (-1...4).contains(green),
            (-1...4).contains(blue)
        else {
            throw .invalidColor
        }
        self.init(unchecked: red, green: green, blue: blue)
    }

    init(unchecked red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var isZero: Bool { red == 0 && green == 0 && blue == 0 }
    public var isOne: Bool { red == 1 && green == 1 && blue == 1 }
}
