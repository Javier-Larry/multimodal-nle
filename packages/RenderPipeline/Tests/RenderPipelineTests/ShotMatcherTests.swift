import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Shot matching")
struct ShotMatcherTests {
    @Test("matches luma with exposure and color with gain")
    func matchesGray() throws {
        let source = ShotColorStats(red: 0.5, green: 0.5, blue: 0.5)
        let target = ShotColorStats(red: 0.25, green: 0.25, blue: 0.25)
        let color = try ShotMatcher.match(source, to: target)
        #expect(abs(color.exposure - (-1)) < 0.01)
        #expect(abs(color.gain.red - 1) < 0.01)
        #expect(abs(color.gain.green - 1) < 0.01)
        #expect(abs(color.gain.blue - 1) < 0.01)
    }

    @Test("warm targets raise red gain and lower blue gain")
    func warms() throws {
        let source = ShotColorStats(red: 0.5, green: 0.5, blue: 0.5)
        let target = ShotColorStats(red: 0.6, green: 0.5, blue: 0.4)
        let color = try ShotMatcher.match(source, to: target)
        #expect(color.gain.red > 1)
        #expect(color.gain.blue < 1)
    }

    @Test("black frames leave the base grade untouched")
    func blackSource() throws {
        let base = try ClipColorGrade(saturation: 0.5)
        let color = try ShotMatcher.match(
            ShotColorStats(red: 0, green: 0, blue: 0),
            to: ShotColorStats(red: 0.5, green: 0.5, blue: 0.5),
            base: base
        )
        #expect(color == base)
    }

    @Test("frame averaging reads BGRA channels")
    func average() throws {
        let buffer = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let stats = try #require(FrameColorStats.average(of: buffer))
        #expect(abs(stats.red - 1) < 0.01)
        #expect(abs(stats.green) < 0.01)
        #expect(abs(stats.blue) < 0.01)
    }
}
