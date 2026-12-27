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

/// The only place raw colour literals live in AppUI.
enum InstrumentColor {
    // Oiled hide chassis and recessed glass. Darkened from the reference so the
    // material sits behind the work instead of reading as a luxury prop.
    static let desk = InstrumentRGB(hex: 0x100D09)
    static let hideDeep = InstrumentRGB(hex: 0x1C150E)
    static let hideBase = InstrumentRGB(hex: 0x2B2016)
    static let hideRaised = InstrumentRGB(hex: 0x3A2A1B)
    static let recess = InstrumentRGB(hex: 0x0C0906)
    static let glass = InstrumentRGB(hex: 0x090907)
    static let glassDeep = InstrumentRGB(hex: 0x050605)
    static let bezel = InstrumentRGB(hex: 0x14100B)

    // Flat text on leather.
    static let bone = InstrumentRGB(hex: 0xF2E9D8)
    static let linen = InstrumentRGB(hex: 0xC9B797)
    static let smoke = InstrumentRGB(hex: 0xA6947A)
    static let engraveInk = InstrumentRGB(hex: 0x1B1408)
    static let cadmiumInk = InstrumentRGB(hex: 0x1B1206)

    // Small functional hardware only.
    static let brassHi = InstrumentRGB(hex: 0xE3C98F)
    static let brass = InstrumentRGB(hex: 0x9C7A45)
    static let brassLo = InstrumentRGB(hex: 0x5E4425)
    static let brassDeep = InstrumentRGB(hex: 0x392A18)
    static let silverHi = InstrumentRGB(hex: 0xEDEFF1)
    static let silver = InstrumentRGB(hex: 0xAEB3B6)
    static let silverLo = InstrumentRGB(hex: 0x6E747A)

    // Functional edge and seam accents.
    static let stitch = InstrumentRGB(hex: 0xC8A46B)
    static let edgeLight = InstrumentRGB(hex: 0x6E5233)

    // Operator, AI, selection and real status lights.
    static let cadmium = InstrumentRGB(hex: 0xF3A64D)
    static let phosphor = InstrumentRGB(hex: 0x7CE8C5)
    static let mercury = InstrumentRGB(hex: 0x82B8FF)
    static let success = InstrumentRGB(hex: 0x7BD8A4)
    static let warning = InstrumentRGB(hex: 0xF5B65E)
    static let danger = InstrumentRGB(hex: 0xFF7666)

    // The agent is the only large cool light in the interface.
    static let orbDeep = InstrumentRGB(hex: 0x10224A)
    static let orbMid = InstrumentRGB(hex: 0x2455A4)
    static let orbCyan = InstrumentRGB(hex: 0x7CE8C5)
    static let orbIce = InstrumentRGB(hex: 0xEFFFFB)
    static let orbEdge = InstrumentRGB(hex: 0xEDEFF1)
    static let orbOrbit = InstrumentRGB(hex: 0x82B8FF)

    // Timeline data colours. They stay low-saturation so they read as content
    // on the warm chassis without turning the timeline into a candy strip.
    static let videoClipTop = InstrumentRGB(hex: 0x456C7A)
    static let videoClipBottom = InstrumentRGB(hex: 0x263F4B)
    static let audioClipTop = InstrumentRGB(hex: 0x5C765E)
    static let audioClipBottom = InstrumentRGB(hex: 0x344632)
    static let markerPurple = InstrumentRGB(hex: 0xB7A0E8)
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
