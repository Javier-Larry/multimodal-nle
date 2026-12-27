import SwiftUI

/// One sRGB colour source shared by SwiftUI and AppKit. Values are stored as
/// channels instead of a platform object so tokens stay `Sendable` and can be
/// asserted for contrast in tests.
struct InstrumentRGB: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }

    func color(opacity: Double) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }

    var hex: String {
        String(
            format: "#%02X%02X%02X",
            Int((red * 255).rounded()),
            Int((green * 255).rounded()),
            Int((blue * 255).rounded())
        )
    }
}

/// The only place raw colour literals live in AppUI. The direction is cold and
/// dark: near-black graphite, brushed steel/chrome, ice-white accents and a
/// strictly greyscale agent. Warm colour is reserved for real status warnings.
enum InstrumentColor {
    // Cold graphite chassis and recessed glass.
    static let desk = InstrumentRGB(hex: 0x050709)
    static let hideDeep = InstrumentRGB(hex: 0x090D11)
    static let hideBase = InstrumentRGB(hex: 0x0F1419)
    static let hideRaised = InstrumentRGB(hex: 0x151C22)
    static let recess = InstrumentRGB(hex: 0x030507)
    static let glass = InstrumentRGB(hex: 0x030506)
    static let glassDeep = InstrumentRGB(hex: 0x010203)
    static let bezel = InstrumentRGB(hex: 0x0E1216)

    // Cool ink on graphite.
    static let bone = InstrumentRGB(hex: 0xE7ECF0)
    static let linen = InstrumentRGB(hex: 0xA7B2BB)
    static let smoke = InstrumentRGB(hex: 0x7C8892)
    static let engraveInk = InstrumentRGB(hex: 0x05080B)
    static let actionInk = InstrumentRGB(hex: 0x05090C)

    // Cold functional hardware only.
    static let steelHi = InstrumentRGB(hex: 0xE6EDF2)
    static let steel = InstrumentRGB(hex: 0x9FABB5)
    static let steelLo = InstrumentRGB(hex: 0x56626C)
    static let steelDeep = InstrumentRGB(hex: 0x2A333A)
    static let chromeHi = InstrumentRGB(hex: 0xF7FAFC)
    static let chrome = InstrumentRGB(hex: 0xBCC7CF)
    static let chromeLo = InstrumentRGB(hex: 0x6B7781)

    // Functional edge and seam accents.
    static let seam = InstrumentRGB(hex: 0x7F8D98)
    static let edgeLight = InstrumentRGB(hex: 0x3A4650)

    // Action, focus, data and real status lights. No warm analogue accent.
    static let actionHi = InstrumentRGB(hex: 0xF3F9FC)
    static let action = InstrumentRGB(hex: 0xCBD9E2)
    static let actionLo = InstrumentRGB(hex: 0x93A5B1)
    static let focus = InstrumentRGB(hex: 0x8CB6D8)
    static let signal = InstrumentRGB(hex: 0xDDF1F7)
    static let success = InstrumentRGB(hex: 0x7BC8A6)
    static let warning = InstrumentRGB(hex: 0xD8A45E)
    static let danger = InstrumentRGB(hex: 0xE57474)

    // The agent is strictly greyscale: every channel in this family is equal.
    static let orbShadow = InstrumentRGB(hex: 0x101010)
    static let orbFacet = InstrumentRGB(hex: 0x4C4C4C)
    static let orbGlow = InstrumentRGB(hex: 0xD0D0D0)
    static let orbCore = InstrumentRGB(hex: 0xFFFFFF)
    static let orbRim = InstrumentRGB(hex: 0xF0F0F0)
    static let orbOrbit = InstrumentRGB(hex: 0xB0B0B0)

    // Timeline data colours. Low-saturation cool content on the dark chassis.
    static let videoClipTop = InstrumentRGB(hex: 0x324B5A)
    static let videoClipBottom = InstrumentRGB(hex: 0x1B2C37)
    static let audioClipTop = InstrumentRGB(hex: 0x3F5B52)
    static let audioClipBottom = InstrumentRGB(hex: 0x23352F)
    static let markerPurple = InstrumentRGB(hex: 0x9F9BC7)
}

enum InstrumentTypography {
    static let display = Font.system(size: 28, weight: .semibold)
    static let title = Font.system(size: 15, weight: .semibold)
    static let section = Font.system(size: 12, weight: .semibold)
    static let body = Font.system(size: 12, weight: .regular)
    static let caption = Font.system(size: 11, weight: .regular)
    static let micro = Font.system(size: 10, weight: .medium)
    static let button = Font.system(size: 12, weight: .semibold)
    static let readout = Font.system(size: 11, weight: .medium, design: .monospaced)
    static let readoutSmall = Font.system(size: 10, weight: .medium, design: .monospaced)
    static let readoutLarge = Font.system(size: 16, weight: .semibold, design: .monospaced)

    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

enum InstrumentMetric {
    static let radiusTag: CGFloat = 3
    static let radiusControl: CGFloat = 6
    static let radiusCard: CGFloat = 8
    static let radiusDialog: CGFloat = 12
    static let hairline: CGFloat = 1
    static let seamInset: CGFloat = 9
    static let sealWidth: CGFloat = 1.5
}

enum InstrumentMotion {
    static let hover = Animation.easeOut(duration: 0.12)
    static let selection = Animation.easeOut(duration: 0.2)
    static let arrival = Animation.easeOut(duration: 0.32)
}

enum InstrumentTexture {
    static let hideGrainName = "hide-grain"
    static let hideGrainExtension = "png"
    static let hideGrainSubdirectory = "Materials"
    static let hideGrainPointSize: CGFloat = 128
    static let hideGrainPixelSize: CGFloat = 256
}
