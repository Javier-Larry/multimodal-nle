import SwiftUI

/// SwiftUI semantic facade over `InstrumentColor`. Existing call sites keep
/// their names while every value now comes from the shared instrument tokens.
enum EditorPalette {
    static let background = InstrumentColor.desk.color
    static let panel = InstrumentColor.hideDeep.color
    static let panelRaised = InstrumentColor.hideRaised.color
    static let surface = InstrumentColor.hideBase.color
    static let recessed = InstrumentColor.recess.color
    static let stroke = InstrumentColor.edgeLight.color(opacity: 0.34)
    static let strongStroke = InstrumentColor.bone.color(opacity: 0.14)

    static let accent = InstrumentColor.mercury.color
    static let accentSoft = InstrumentColor.mercury.color(opacity: 0.16)
    static let export = InstrumentColor.cadmium.color
    static let assistantSignal = InstrumentColor.phosphor.color
    static let success = InstrumentColor.success.color
    static let warning = InstrumentColor.warning.color
    static let danger = InstrumentColor.danger.color
    static let onCadmium = InstrumentColor.cadmiumInk.color

    static let primaryText = InstrumentColor.bone.color
    static let secondaryText = InstrumentColor.linen.color
    static let tertiaryText = InstrumentColor.smoke.color

    static let brass = InstrumentColor.brass.color
    static let brassMuted = InstrumentColor.brassLo.color
    static let silver = InstrumentColor.silver.color
}
