import AppKit

extension InstrumentRGB {
    /// The AppKit-side bridge. Both palettes read the same channel values, so
    /// SwiftUI chrome and the custom-drawn timeline cannot drift apart.
    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    var cgColor: CGColor {
        nsColor.cgColor
    }
}

@MainActor
enum InstrumentAppKitFont {
    static let readout = NSFont.monospacedDigitSystemFont(
        ofSize: 10,
        weight: .medium
    )
    static let label = NSFont.systemFont(ofSize: 10, weight: .medium)
    static let section = NSFont.systemFont(ofSize: 11, weight: .semibold)
}
