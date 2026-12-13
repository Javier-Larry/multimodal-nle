import Foundation
import Testing
import TimelineCore

private func colorRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: rt(start), end: rt(end))
}

private func colorProject(_ clip: Clip) throws -> Project {
    let track = try Track(kind: .video, clips: [clip])
    return try Project(
        frameRate: rt(30),
        sequences: [try Sequence(name: "Color", tracks: [track])]
    )
}

private func onlyClip(in project: Project) throws -> Clip {
    try #require(project.sequences.first?.tracks.first?.clips.first)
}

@Suite("Clip color")
struct ClipColorTests {
    @Test("identity grade and no LUT are the defaults")
    func defaults() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: colorRange(0, 4),
            destRange: colorRange(0, 4)
        )

        #expect(clip.color == .identity)
        #expect(clip.color.isIdentity)
        #expect(clip.lut == nil)
    }

    @Test("rejects out-of-range grade values")
    func rejectsInvalidGrade() {
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(exposure: 5)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(contrast: -1.5)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(saturation: -0.1)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(temperature: 2)
        }
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(tint: .nan)
        }
    }

    @Test("validates LUT path, grid, and strength")
    func validatesLUT() {
        #expect(throws: TimelineModelError.invalidLUT) {
            _ = try ClipLUT(path: "", gridSize: 16)
        }
        #expect(throws: TimelineModelError.invalidLUT) {
            _ = try ClipLUT(path: "/tmp/a.cube", gridSize: 1)
        }
        #expect(throws: TimelineModelError.invalidLUT) {
            _ = try ClipLUT(path: "/tmp/a.cube", gridSize: 65)
        }
        #expect(throws: TimelineModelError.invalidLUT) {
            _ = try ClipLUT(path: "/tmp/a.cube", gridSize: 16, strength: 1.1)
        }
        #expect(throws: TimelineModelError.invalidLUT) {
            _ = try ClipLUT(path: "/tmp/a.cube", gridSize: 16, strength: -0.1)
        }
    }

    @Test("JSON round-trips grade and LUT and omits identity")
    func jsonRoundTrip() throws {
        let color = try ClipColorGrade(
            exposure: 1,
            contrast: 0.2,
            saturation: 0.5,
            temperature: -0.3,
            tint: 0.1
        )
        let lut = try ClipLUT(
            path: "/tmp/warm.cube",
            gridSize: 16,
            strength: 0.8
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: colorRange(0, 4),
            destRange: colorRange(0, 4),
            color: color,
            lut: lut
        )

        let data = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded == clip)

        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("\"color\""))
        #expect(text.contains("\"lut\""))

        let plain = try Clip(
            assetID: AssetID(),
            sourceRange: colorRange(0, 4),
            destRange: colorRange(0, 4)
        )
        let plainText = try #require(
            String(
                data: try JSONEncoder().encode(plain),
                encoding: .utf8
            )
        )
        #expect(!plainText.contains("\"color\""))
        #expect(!plainText.contains("\"lut\""))
    }

    @Test("partial color JSON falls back to identity values")
    func partialColorJSON() throws {
        let decoded = try JSONDecoder().decode(
            ClipColorGrade.self,
            from: Data(#"{"exposure":1}"#.utf8)
        )

        #expect(decoded.exposure == 1)
        #expect(decoded.contrast == 0)
        #expect(decoded.saturation == 1)
        #expect(decoded.temperature == 0)
        #expect(decoded.tint == 0)
    }

    @Test("decoding rejects an invalid grade or LUT")
    func decoderRejectsInvalidValues() {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                ClipColorGrade.self,
                from: Data(#"{"saturation":5}"#.utf8)
            )
        }
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                ClipLUT.self,
                from: Data(#"{"path":"","gridSize":16}"#.utf8)
            )
        }
    }

    @Test("split, trim, and speed preserve color and LUT")
    func editsPreserveColor() throws {
        let color = try ClipColorGrade(exposure: 1, saturation: 0.4)
        let lut = try ClipLUT(path: "/tmp/a.cube", gridSize: 2)
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: colorRange(0, 4),
            destRange: colorRange(0, 4),
            color: color,
            lut: lut
        )
        let project = try colorProject(clip)

        let split = try project.splittingClip(clip.id, at: rt(2))
        let parts = try #require(split.sequences.first?.tracks.first?.clips)
        #expect(parts.count == 2)
        #expect(parts.allSatisfy { $0.color == color && $0.lut == lut })

        let trimmed = try project.trimmingClip(
            clip.id,
            sourceRange: colorRange(1, 4),
            destRange: colorRange(1, 4)
        )
        #expect(try onlyClip(in: trimmed).color == color)
        #expect(try onlyClip(in: trimmed).lut == lut)

        let faster = try project.settingClipSpeed(
            clip.id,
            to: try ClipSpeed(num: 2, den: 1)
        )
        #expect(try onlyClip(in: faster).color == color)
        #expect(try onlyClip(in: faster).lut == lut)
    }

    @Test("color and LUT setters replace one clip")
    func setters() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: colorRange(0, 4),
            destRange: colorRange(0, 4)
        )
        let project = try colorProject(clip)
        let color = try ClipColorGrade(saturation: 0.2, temperature: 0.4)
        let lut = try ClipLUT(path: "/tmp/b.cube", gridSize: 32, strength: 0.5)

        let graded = try project.settingClipColor(clip.id, color: color)
        #expect(try onlyClip(in: graded).color == color)
        #expect(try onlyClip(in: graded).lut == nil)

        let lutted = try graded.settingClipLUT(clip.id, lut: lut)
        #expect(try onlyClip(in: lutted).lut == lut)
        #expect(try onlyClip(in: lutted).color == color)

        let cleared = try lutted.settingClipLUT(clip.id, lut: nil)
        #expect(try onlyClip(in: cleared).lut == nil)
    }

    @Test("lift, gamma, and gain validate per field and round-trip")
    func liftGammaGain() throws {
        let lift = try ColorGradeRGB(red: -0.2, green: 0, blue: 0.2)
        let gamma = try ColorGradeRGB(red: 1.1, green: 1, blue: 0.9)
        let gain = try ColorGradeRGB(red: 1.2, green: 1, blue: 0.8)
        let color = try ClipColorGrade(
            exposure: 0.2,
            lift: lift,
            gamma: gamma,
            gain: gain
        )
        #expect(!color.isIdentity)
        let data = try JSONEncoder().encode(color)
        let decoded = try JSONDecoder().decode(
            ClipColorGrade.self,
            from: data
        )
        #expect(decoded == color)
        #expect(decoded.lift == lift)

        let wideLift = try ColorGradeRGB(red: 2, green: 0, blue: 0)
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(lift: wideLift)
        }
        let zeroGamma = try ColorGradeRGB(red: 0, green: 0, blue: 0)
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(gamma: zeroGamma)
        }
        let highGain = try ColorGradeRGB(red: -0.5, green: 1, blue: 1)
        #expect(throws: TimelineModelError.invalidColor) {
            _ = try ClipColorGrade(gain: highGain)
        }
    }
}
