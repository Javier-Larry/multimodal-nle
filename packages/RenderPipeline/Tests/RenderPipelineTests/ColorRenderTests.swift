// swiftlint:disable file_length inclusive_language
import CoreVideo
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func halfFrameMask(inverted: Bool = false) throws -> MaskCoverage {
    let mask = try ClipMask(
        points: [
            try MaskPoint(x: 0, y: 0),
            try MaskPoint(x: 0.5, y: 0),
            try MaskPoint(x: 0.5, y: 1),
            try MaskPoint(x: 0, y: 1)
        ],
        isInverted: inverted
    )
    return try #require(MaskRasterizer.coverage(masks: [mask], size: 64))
}

@Suite("Color and key renderer")
struct ColorRenderTests {
    @Test("saturation zero collapses red to gray")
    func desaturates() throws {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 255, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    color: try ClipColorGrade(saturation: 0)
                )
            ],
            to: destination
        )

        let color = try pixel(in: destination, column: 4, row: 4)
        #expect(abs(Int(color.red) - 54) <= 6)
        #expect(abs(Int(color.green) - 54) <= 6)
        #expect(abs(Int(color.blue) - 54) <= 6)
    }

    @Test("exposure brightens a dark source")
    func exposure() throws {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 40, green: 40, red: 40, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    color: try ClipColorGrade(exposure: 2)
                )
            ],
            to: destination
        )

        let color = try pixel(in: destination, column: 4, row: 4)
        #expect(Int(color.red) > 120)
        #expect(Int(color.green) > 120)
        #expect(Int(color.blue) > 120)
    }

    @Test("a LUT replaces the graded color")
    func appliesLUT() throws {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 255, green: 255, red: 255, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 255, green: 0, red: 0, alpha: 255)
        )
        let table = LUTTable(
            size: 2,
            entries: [Double](repeating: 0, count: 2 * 2 * 2 * 3)
        )

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    lut: table,
                    lutStrength: 1
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 4, row: 4),
            red: 0,
            green: 0,
            blue: 0,
            tolerance: 2
        )
    }

    @Test("a green screen keys out but keeps foreground colors")
    func chromaKey() throws {
        let renderer = try MetalFrameRenderer()
        let green = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 20, green: 220, red: 10, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )
        let background = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 200, green: 30, red: 30, alpha: 255)
        )
        let key = try ClipChromaKey(
            keyColor: .green,
            tolerance: 0.25,
            softness: 0.1,
            spill: 0.8
        )

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: background,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal
                ),
                MetalFrameLayer(
                    pixelBuffer: green,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    chromaKey: key
                )
            ],
            to: destination
        )

        // The background layer is exactly what remains after the key.
        expectColor(
            try pixel(in: destination, column: 4, row: 4),
            red: 30,
            green: 30,
            blue: 200
        )
    }

    @Test("despill pulls green out of a partially keyed edge")
    func despill() throws {
        let renderer = try MetalFrameRenderer()
        let edge = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 40, green: 200, red: 20, alpha: 255)
        )
        let plain = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )
        let despilled = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        for (destination, spill) in [(plain, 0.0), (despilled, 1.0)] {
            let key = try ClipChromaKey(
                keyColor: .green,
                tolerance: 0.02,
                softness: 1,
                spill: spill
            )
            try renderer.render(
                layers: [
                    MetalFrameLayer(
                        pixelBuffer: edge,
                        transform: .identity,
                        preferredTransform: .identity,
                        opacity: 1,
                        blendMode: .normal,
                        chromaKey: key
                    )
                ],
                to: destination
            )
        }

        let plainColor = try pixel(in: plain, column: 4, row: 4)
        let despilledColor = try pixel(in: despilled, column: 4, row: 4)
        // The edge keeps partial coverage; despill must pull the remaining
        // green toward the red/blue floor.
        #expect(despilledColor.green < plainColor.green)
        #expect(Int(despilledColor.green) <= 100)
    }

    @Test("lift, gamma, and gain shift channels independently")
    func liftGammaGain() throws {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 120, green: 120, red: 120, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )
        let color = try ClipColorGrade(
            lift: ColorGradeRGB(red: 0, green: 0, blue: 0.2),
            gain: ColorGradeRGB(red: 1.4, green: 1, blue: 1)
        )
        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    color: color
                )
            ],
            to: destination
        )
        let pixelColor = try pixel(in: destination, column: 4, row: 4)
        #expect(Int(pixelColor.red) > Int(pixelColor.green) + 20)
        #expect(Int(pixelColor.blue) > Int(pixelColor.green) + 20)
    }
}

@Suite("Secondary grade qualifier")
struct SecondaryGradeRenderTests {
    private func render(
        sourceColor: BGRA,
        secondary: ClipSecondaryGrade
    ) throws -> BGRA {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(
            width: 4,
            height: 4,
            color: sourceColor
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )
        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    secondary: secondary
                )
            ],
            to: destination
        )
        return try pixel(in: destination, column: 4, row: 4)
    }

    @Test("grades only the qualified hue and leaves other hues alone")
    func isolatesHue() throws {
        let secondary = try ClipSecondaryGrade(
            hueCenter: 0,
            hueWidth: 0.05,
            softness: 0.02,
            grade: try ClipColorGrade(saturation: 0)
        )
        let red = try render(
            sourceColor: BGRA(blue: 0, green: 0, red: 255, alpha: 255),
            secondary: secondary
        )
        // Red collapses to luma 0.2126 * 255.
        #expect(abs(Int(red.red) - 54) <= 12)
        #expect(abs(Int(red.green) - 54) <= 12)
        #expect(abs(Int(red.blue) - 54) <= 12)

        let blue = try render(
            sourceColor: BGRA(blue: 255, green: 0, red: 0, alpha: 255),
            secondary: secondary
        )
        expectColor(blue, red: 0, green: 0, blue: 255, tolerance: 4)
    }

    @Test("inverted qualifier grades every hue except the selected one")
    func invertsQualifier() throws {
        let secondary = try ClipSecondaryGrade(
            hueCenter: 0,
            hueWidth: 0.05,
            softness: 0.02,
            invert: true,
            grade: try ClipColorGrade(saturation: 0)
        )
        let red = try render(
            sourceColor: BGRA(blue: 0, green: 0, red: 255, alpha: 255),
            secondary: secondary
        )
        expectColor(red, red: 255, green: 0, blue: 0, tolerance: 4)

        let blue = try render(
            sourceColor: BGRA(blue: 255, green: 0, red: 0, alpha: 255),
            secondary: secondary
        )
        #expect(abs(Int(blue.red) - 18) <= 12)
        #expect(abs(Int(blue.green) - 18) <= 12)
        #expect(abs(Int(blue.blue) - 18) <= 12)
    }

    @Test("saturation and luminance ranges narrow the qualifier")
    func narrowsBySaturationAndLuminance() throws {
        // Blue has saturation 1; capping the range at 0.5 excludes it.
        let excluded = try ClipSecondaryGrade(
            hueCenter: 2.0 / 3.0,
            hueWidth: 0.1,
            softness: 0.02,
            saturationHigh: 0.5,
            grade: try ClipColorGrade(saturation: 0)
        )
        let blue = try render(
            sourceColor: BGRA(blue: 255, green: 0, red: 0, alpha: 255),
            secondary: excluded
        )
        expectColor(blue, red: 0, green: 0, blue: 255, tolerance: 4)
    }
}

@Suite("RGB color curves")
struct ColorCurveRenderTests {
    private func render(
        sourceColor: BGRA,
        curves: ClipColorCurves
    ) throws -> BGRA {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(width: 4, height: 4, color: sourceColor)
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )
        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    color: try ClipColorGrade(curves: curves)
                )
            ],
            to: destination
        )
        return try pixel(in: destination, column: 4, row: 4)
    }

    @Test("master curve maps midtones down and keeps endpoints")
    func masterCurve() throws {
        let curves = try ClipColorCurves(
            master: [
                try ColorCurvePoint(x: 0, y: 0),
                try ColorCurvePoint(x: 1, y: 0.5)
            ]
        )
        let mid = try render(
            sourceColor: BGRA(blue: 128, green: 128, red: 128, alpha: 255),
            curves: curves
        )
        #expect(abs(Int(mid.red) - 64) <= 8)
        #expect(abs(Int(mid.green) - 64) <= 8)
        #expect(abs(Int(mid.blue) - 64) <= 8)

        let black = try render(
            sourceColor: BGRA(blue: 0, green: 0, red: 0, alpha: 255),
            curves: curves
        )
        expectColor(black, red: 0, green: 0, blue: 0, tolerance: 3)
    }

    @Test("per-channel curve affects only its channel")
    func redCurve() throws {
        let curves = try ClipColorCurves(
            red: [
                try ColorCurvePoint(x: 0, y: 0),
                try ColorCurvePoint(x: 1, y: 0.4)
            ]
        )
        let red = try render(
            sourceColor: BGRA(blue: 0, green: 0, red: 255, alpha: 255),
            curves: curves
        )
        #expect(abs(Int(red.red) - 102) <= 8)
        #expect(Int(red.green) <= 3)
        #expect(Int(red.blue) <= 3)
    }

    @Test("inverted master curve turns white to black")
    func invertCurve() throws {
        let curves = try ClipColorCurves(
            master: [
                try ColorCurvePoint(x: 0, y: 1),
                try ColorCurvePoint(x: 1, y: 0)
            ]
        )
        let white = try render(
            sourceColor: BGRA(blue: 255, green: 255, red: 255, alpha: 255),
            curves: curves
        )
        expectColor(white, red: 0, green: 0, blue: 0, tolerance: 3)
    }
}

// swiftlint:enable file_length inclusive_language
