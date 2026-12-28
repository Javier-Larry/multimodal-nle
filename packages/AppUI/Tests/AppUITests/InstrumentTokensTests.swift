import AppKit
import SwiftUI
import Testing
@testable import AppUI

@MainActor
@Suite("Instrument design tokens")
struct InstrumentTokensTests {
    private func luminance(_ color: InstrumentRGB) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045
                ? channel / 12.92
                : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red)
            + 0.7152 * linear(color.green)
            + 0.0722 * linear(color.blue)
    }

    private func contrast(_ first: InstrumentRGB, _ second: InstrumentRGB) -> Double {
        let values = [luminance(first), luminance(second)].sorted(by: >)
        return (values[0] + 0.05) / (values[1] + 0.05)
    }

    @Test("body text stays readable on every leather surface")
    func textContrast() {
        let surfaces = [
            ("desk", InstrumentColor.desk),
            ("chassis", InstrumentColor.hideDeep),
            ("panel", InstrumentColor.hideBase),
            ("raised", InstrumentColor.hideRaised)
        ]
        for (name, surface) in surfaces {
            #expect(contrast(InstrumentColor.bone, surface) >= 7, "bone on \(name)")
            #expect(contrast(InstrumentColor.linen, surface) >= 4.5, "linen on \(name)")
            #expect(contrast(InstrumentColor.smoke, surface) >= 4.5, "smoke on \(name)")
        }
    }

    @Test("interactive and engraving ink meet their contrast floors")
    func interactiveContrast() {
        #expect(contrast(InstrumentColor.actionInk, InstrumentColor.action) >= 4.5)
        #expect(contrast(InstrumentColor.engraveInk, InstrumentColor.steelHi) >= 4.5)
        #expect(contrast(InstrumentColor.engraveInk, InstrumentColor.steel) >= 4.5)
        #expect(contrast(InstrumentColor.focus, InstrumentColor.hideRaised) >= 3)
        #expect(contrast(InstrumentColor.signal, InstrumentColor.hideBase) >= 4.5)
        #expect(contrast(InstrumentColor.danger, InstrumentColor.hideRaised) >= 4.5)
        #expect(contrast(InstrumentColor.warning, InstrumentColor.hideRaised) >= 4.5)
    }

    @Test("AppKit bridge mirrors the token source of truth")
    func appKitBridge() throws {
        let samples: [(String, InstrumentRGB)] = [
            ("desk", InstrumentColor.desk),
            ("hideRaised", InstrumentColor.hideRaised),
            ("bone", InstrumentColor.bone),
            ("steel", InstrumentColor.steel),
            ("charcoalInk", InstrumentColor.engraveInk),
            ("action", InstrumentColor.action),
            ("ice", InstrumentColor.signal),
            ("frost", InstrumentColor.focus),
            ("orbCore", InstrumentColor.orbCore)
        ]
        for (name, token) in samples {
            let converted = try #require(
                token.nsColor.usingColorSpace(.sRGB),
                "NSColor conversion for \(name)"
            )
            #expect(abs(converted.redComponent - token.red) < 0.0001, "red for \(name)")
            #expect(abs(converted.greenComponent - token.green) < 0.0001, "green for \(name)")
            #expect(abs(converted.blueComponent - token.blue) < 0.0001, "blue for \(name)")
            #expect(abs(converted.alphaComponent - 1) < 0.0001, "alpha for \(name)")
        }
        let fromSwiftUI = try #require(
            NSColor(InstrumentColor.action.color).usingColorSpace(.sRGB)
        )
        #expect(abs(fromSwiftUI.redComponent - InstrumentColor.action.red) < 0.0001)
    }

    @Test("neutral orb tokens stay greyscale; the asking accent is cyan-blue")
    func orbGreyscale() {
        let tokens = [
            ("orbShadow", InstrumentColor.orbShadow),
            ("orbFacet", InstrumentColor.orbFacet),
            ("orbGlow", InstrumentColor.orbGlow),
            ("orbCore", InstrumentColor.orbCore),
            ("orbRim", InstrumentColor.orbRim),
            ("orbOrbit", InstrumentColor.orbOrbit)
        ]
        for (name, token) in tokens {
            #expect(token.red == token.green, "red/green for \(name)")
            #expect(token.green == token.blue, "green/blue for \(name)")
        }
        // The orb's only chromatic state (waiting for the user) uses an
        // orb-local accent family; it must stay visibly cyan-blue, never grey.
        let accent = [
            ("askingEdge", AgentOrbColor.askingEdge),
            ("askingCore", AgentOrbColor.askingCore),
            ("askingOrbit", AgentOrbColor.askingOrbit),
            ("askingHalo", AgentOrbColor.askingHalo)
        ]
        for (name, token) in accent {
            #expect(token.blue > token.green, "blue/green for \(name)")
            #expect(token.green > token.red, "green/red for \(name)")
        }
        #expect(AgentOrbActivity.asking.palette == .asking)
        #expect(AgentOrbActivity.idle.palette == .monochrome)
        #expect(AgentOrbActivity.working.palette == .monochrome)
        #expect(AgentOrbActivity.streaming.palette == .monochrome)
        #expect(AgentOrbActivity.attention.palette == .monochrome)
    }

    @Test("the generated hide grain resource loads and tiles at 128 points")
    func hideGrainResource() throws {
        let image = try #require(InstrumentTextures.hideGrain)
        #expect(image.size == NSSize(width: 128, height: 128))
        let bitmap = try #require(
            image.representations.compactMap { $0 as? NSBitmapImageRep }.first
        )
        #expect(bitmap.pixelsWide == 256)
        #expect(bitmap.pixelsHigh == 256)
    }
}
