import AppKit
import SwiftUI
import Testing
@testable import AppUI

@MainActor
@Suite("Agent orb static renders")
struct AgentOrbSnapshotTests {
    private func pngData<V: View>(_ view: V, scale: CGFloat = 1) throws -> Data {
        let renderer = ImageRenderer(
            content: view.environment(\.colorScheme, .dark)
        )
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        return try #require(
            NSBitmapImageRep(cgImage: image).representation(
                using: .png,
                properties: [:]
            )
        )
    }

    private func alpha(_ image: CGImage, sampleX: Int, sampleY: Int) -> CGFloat {
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data) else {
            return -1
        }
        let bytesPerPixel = image.bitsPerPixel / 8
        let bytesPerRow = image.bytesPerRow
        let offset = sampleY * bytesPerRow + sampleX * bytesPerPixel
        let alphaInfo = image.alphaInfo
        switch alphaInfo {
        case .premultipliedLast, .last:
            return CGFloat(bytes[offset + 3]) / 255
        default:
            return -1
        }
    }

    @Test("fixed orb frames render deterministically with transparent corners")
    func deterministicFrame() throws {
        let size = CGSize(width: 152, height: 152)
        let frame = AgentOrbProjector.frame(
            phase: .still(activity: .idle),
            activity: .idle,
            size: size
        )
        let view = AgentOrbCanvasView(frame: frame)
            .environment(\.agentOrbRenderMode, .still)
        let first = try pngData(view, scale: 1)
        let second = try pngData(view, scale: 1)
        #expect(first == second)
        #expect(first.count > 2_000)
        let image = try #require(NSBitmapImageRep(data: first)?.cgImage)
        #expect(alpha(image, sampleX: image.width / 2, sampleY: image.height / 2) > 0.2)
        #expect(alpha(image, sampleX: 1, sampleY: 1) < 0.02)
    }

    @Test("hero aperture renders the three real states for visual review")
    func heroStates() throws {
        for activity in [AgentOrbActivity.idle, .working, .streaming, .attention] {
            let name = switch activity {
            case .idle: "idle"
            case .working: "working"
            case .streaming: "streaming"
            case .attention: "attention"
            }
            let content = ZStack {
                InstrumentSurfaceBackground(
                    kind: .chassis,
                    cornerRadius: 18,
                    grain: true
                )
                AgentOrbAperture(activity: activity)
            }
            .frame(width: 300, height: 300)
            .environment(\.agentOrbRenderMode, .still)
            let data = try pngData(content, scale: 2)
            #expect(data.count > 10_000)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("nucleus-aperture-\(name).png")
            try data.write(to: url)
            print("orb snapshot: \(url.path)")
        }
    }
}
