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

    static let accent = InstrumentColor.focus.color
    static let accentSoft = InstrumentColor.focus.color(opacity: 0.16)
    static let export = InstrumentColor.action.color
    static let assistantSignal = InstrumentColor.signal.color
    static let success = InstrumentColor.success.color
    static let warning = InstrumentColor.warning.color
    static let danger = InstrumentColor.danger.color

    static let primaryText = InstrumentColor.bone.color
    static let secondaryText = InstrumentColor.linen.color
    static let tertiaryText = InstrumentColor.smoke.color

}
