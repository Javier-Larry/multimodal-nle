import Foundation
import Testing
import TimelineCore

@Suite("Clip color curves")
struct ClipColorCurvesTests {
    @Test("validates point count, bounds, and increasing x")
    func validates() throws {
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ColorCurvePoint(x: -0.1, y: 0)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ColorCurvePoint(x: 0.5, y: 1.2)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorCurves(
                master: [try ColorCurvePoint(x: 0.5, y: 0.5)]
            )
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorCurves(
                master: [
                    try ColorCurvePoint(x: 0.5, y: 0),
                    try ColorCurvePoint(x: 0.5, y: 1)
                ]
            )
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorCurves(
                red: (0..<17).map { index in
                    try ColorCurvePoint(x: Double(index) / 16, y: 0.5)
                }
            )
        }
        #expect(try ClipColorCurves().isIdentity)
    }

    @Test("maps master then per-channel piecewise linearly")
    func maps() throws {
        let curves = try ClipColorCurves(
            master: [
                try ColorCurvePoint(x: 0, y: 0),
                try ColorCurvePoint(x: 0.5, y: 1),
                try ColorCurvePoint(x: 1, y: 1)
            ],
            red: [
                try ColorCurvePoint(x: 0, y: 0),
                try ColorCurvePoint(x: 1, y: 0.5)
            ]
        )
        // Input 0.25 -> master 0.5 -> red 0.25, green stays 0.5, blue 0.5.
        #expect(abs(curves.mapped(0.25, channel: 0) - 0.25) < 1e-9)
        #expect(abs(curves.mapped(0.25, channel: 1) - 0.5) < 1e-9)
        #expect(abs(curves.mapped(0.25, channel: 2) - 0.5) < 1e-9)
        // Endpoint holding.
        #expect(abs(curves.mapped(1, channel: 0) - 0.5) < 1e-9)
    }

    @Test("grade round-trips curves and omits identity")
    func gradeJSON() throws {
        let curves = try ClipColorCurves(
            blue: [
                try ColorCurvePoint(x: 0, y: 0.1),
                try ColorCurvePoint(x: 1, y: 0.9)
            ]
        )
        let grade = try ClipColorGrade(exposure: 0.5, curves: curves)
        #expect(grade.curves == curves)
        let data = try JSONEncoder().encode(grade)
        let decoded = try JSONDecoder().decode(ClipColorGrade.self, from: data)
        #expect(decoded.curves == curves)
        let identity = try ClipColorGrade(curves: try ClipColorCurves())
        #expect(identity.curves == nil)
        #expect(identity.isIdentity)
    }
}

@Suite("Curve evaluation edge cases")
struct ClipColorCurvesEdgeTests {
    @Test("empty curves are identity and endpoints hold")
    func endpoints() throws {
        let curves = try ClipColorCurves(
            master: [
                try ColorCurvePoint(x: 0.2, y: 0.1),
                try ColorCurvePoint(x: 0.8, y: 0.9)
            ]
        )
        #expect(curves.mapped(0, channel: 1) == 0.1)
        #expect(curves.mapped(1, channel: 1) == 0.9)
        #expect(abs(curves.mapped(0.5, channel: 1) - 0.5) < 1e-9)
        #expect(abs(curves.mapped(0.5, channel: 7) - 0.5) < 1e-9)
        #expect(ClipColorCurves.identity.mapped(0.3, channel: 0) == 0.3)
    }

    @Test("decoder fills missing channels and rejects bad ordering")
    func decoding() throws {
        let decoded = try JSONDecoder().decode(
            ClipColorCurves.self,
            from: Data("{\"master\":[{\"x\":0,\"y\":0},{\"x\":1,\"y\":1}]}".utf8)
        )
        #expect(decoded.red.isEmpty)
        #expect(decoded.green.isEmpty)
        #expect(decoded.blue.isEmpty)
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorCurves(
                blue: [
                    try ColorCurvePoint(x: 0.7, y: 0.5),
                    try ColorCurvePoint(x: 0.2, y: 0.5)
                ]
            )
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipSecondaryGrade(
                hueCenter: 0.5,
                hueWidth: 0.1,
                saturationLow: 0.9,
                saturationHigh: 0.1,
                grade: try ClipColorGrade()
            )
        }
    }
}
