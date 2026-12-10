import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Export settings")
struct ExportSettingsTests {
    @Test("platform presets use the expected container and size")
    func presets() throws {
        let url = URL(fileURLWithPath: "/tmp/preset.mp4")

        let douyin = try ExportPreset.douyinVertical.settings(outputURL: url)
        #expect(douyin.codec == .h264)
        #expect(douyin.width == 1080)
        #expect(douyin.height == 1920)
        #expect(douyin.frameRate == (try RationalTime(num: 30, den: 1)))

        let archive = try ExportPreset.proResArchive.settings(outputURL: url)
        #expect(archive.codec == .proRes422)
        #expect(archive.width == 1920)
        #expect(archive.codec.fileExtension == "mov")
    }

    @Test("odd dimensions are rejected")
    func rejectsOddDimensions() {
        #expect(throws: ExportError.self) {
            _ = try ExportSettings(
                codec: .h264,
                width: 1919,
                height: 1080,
                frameRate: ExportPreset.defaultFrameRate,
                outputURL: URL(fileURLWithPath: "/tmp/odd.mp4")
            )
        }
    }

    @Test("a zero frame rate is rejected")
    func rejectsZeroFrameRate() {
        #expect(throws: ExportError.self) {
            _ = try ExportSettings(
                codec: .h264,
                width: 1920,
                height: 1080,
                frameRate: .zero,
                outputURL: URL(fileURLWithPath: "/tmp/zero.mp4")
            )
        }
    }
}
