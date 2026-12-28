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

    private func orbImage(
        activity: AgentOrbActivity,
        size: CGFloat = 152,
        reduceTransparency: Bool = false
    ) throws -> (frame: AgentOrbFrame, image: CGImage) {
        let frame = AgentOrbProjector.frame(
            phase: .still(activity: activity),
            activity: activity,
            size: CGSize(width: size, height: size)
        )
        let view = AgentOrbCanvasView(
            frame: frame,
            reduceTransparency: reduceTransparency
        )
            .frame(width: size, height: size)
            .environment(\.agentOrbRenderMode, .still)
        let data = try pngData(view, scale: 1)
        let image = try #require(NSBitmapImageRep(data: data)?.cgImage)
        return (frame, image)
    }

    private func renderFrame(
        _ frame: AgentOrbFrame,
        reduceTransparency: Bool = true
    ) throws -> CGImage {
        let view = AgentOrbCanvasView(
            frame: frame,
            reduceTransparency: reduceTransparency
        )
            .frame(width: frame.canvasSize.width, height: frame.canvasSize.height)
            .environment(\.agentOrbRenderMode, .still)
        let data = try pngData(view, scale: 1)
        let image = try #require(NSBitmapImageRep(data: data)?.cgImage)
        return image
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

    @Test("faces alone paint nothing: the painter never fills a triangular facet")
    func hollowWireframe() throws {
        let side: CGFloat = 360
        let giantFace = AgentOrbProjectedFace(
            points: [
                CGPoint(x: 40, y: 40),
                CGPoint(x: 320, y: 40),
                CGPoint(x: 180, y: 320)
            ],
            depth: 1,
            shade: 1,
            rim: 0
        )
        let faceOnly = AgentOrbFrame(
            canvasSize: CGSize(width: side, height: side),
            center: CGPoint(x: side / 2, y: side / 2),
            coreRadius: 120,
            haloRadius: 180,
            faces: [giantFace],
            edges: [],
            backEdges: [],
            vertices: [],
            backOrbits: [],
            frontOrbits: [],
            backNodes: [],
            frontNodes: [],
            glow: 0,
            breathPulse: 0,
            activity: .asking,
            showOrbits: false,
            highDetail: false
        )
        // With glow zeroed, a filled triangle would leave thousands of opaque
        // pixels; the hollow painter must leave none at all.
        let faceImage = try renderFrame(faceOnly)
        let faceTotals = channelTotals(faceImage)
        #expect(faceTotals.alpha < 0.001, "filled \(faceTotals.alpha)")
        #expect(alpha(faceImage, sampleX: 180, sampleY: 100) < 0.001)
        #expect(faceOnly.activity.paintPlan.fillsFaces == false)
    }

    @Test("the rendered lattice is see-through: interior samples are translucent")
    func hollowLattice() throws {
        let (frame, image) = try orbImage(
            activity: .idle,
            size: 360,
            reduceTransparency: true
        )
        #expect(frame.faces.count >= 8)
        #expect(!frame.activity.paintPlan.fillsFaces)
        // Points a quarter of the way from each edge into every front face are
        // far from that face's own strokes. In the old solid painter they were
        // ~0.95 opaque; in a hollow lattice only soft atmosphere remains.
        let interiorAlphas = interiorSamples(frame: frame, image: image)
        // A few samples can still land on another limb's stroke or a vertex
        // glow, so no single sample is pinned; the interior as a whole must
        // read as empty space rather than facet fill.
        let meanInterior = interiorAlphas.reduce(0, +) / CGFloat(interiorAlphas.count)
        #expect(interiorAlphas.allSatisfy { $0 >= 0 && $0 < 0.9 })
        let translucent = interiorAlphas.filter { $0 < 0.5 }.count
        #expect(translucent >= interiorAlphas.count * 4 / 5)
        #expect(meanInterior < 0.35, "mean interior alpha \(meanInterior)")
        // The lattice itself still renders: strokes and vertex points exist.
        let totals = channelTotals(image)
        #expect(totals.alpha > 200)
        let pixels = image.width * image.height
        let bright = stride(from: 0, to: pixels, by: 1).filter { index in
            alpha(
                image,
                sampleX: index % image.width,
                sampleY: index / image.width
            ) > 0.5
        }
        #expect(bright.count > 150)
    }

    @Test("asking renders cyan-blue while idle/working/streaming/error stay neutral grey")
    func askingTurnsCyan() throws {
        var blueExcess: [AgentOrbActivity: Double] = [:]
        for activity in AgentOrbActivity.allCases {
            let (_, image) = try orbImage(activity: activity)
            let totals = channelTotals(image)
            #expect(totals.alpha > 200, "nothing rendered for \(activity)")
            let blueMinusRed = (totals.blue - totals.red) / totals.alpha
            let greenMinusRed = (totals.green - totals.red) / totals.alpha
            blueExcess[activity] = blueMinusRed
            if activity == .asking {
                #expect(blueMinusRed > 0.12, "asking must be visibly cyan")
                #expect(greenMinusRed > 0.05, "asking must be cyan-blue, not pure blue")
                #expect(totals.blue > totals.green)
            } else {
                #expect(abs(blueMinusRed) < 0.02, "\(activity) must stay grey")
                #expect(abs(greenMinusRed) < 0.02, "\(activity) must stay grey")
                #expect(
                    abs(totals.blue - totals.red) < 0.02 * totals.alpha,
                    "\(activity) must not pick up a hue"
                )
            }
        }
        let neutralMax = AgentOrbActivity.allCases
            .filter { $0 != .asking }
            .compactMap { blueExcess[$0] }
            .map(abs)
            .max() ?? 0
        #expect((blueExcess[.asking] ?? 0) > neutralMax + 0.1)
    }

    @Test("hero aperture renders all real states for visual review")
    func heroStates() throws {
        for activity in AgentOrbActivity.allCases {
            let name = switch activity {
            case .idle: "idle"
            case .working: "working"
            case .streaming: "streaming"
            case .asking: "asking"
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

private extension AgentOrbSnapshotTests {
    struct ChannelTotals {
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var alpha = 0.0
    }

    /// Sums premultiplied sRGB channels over the whole image. Drawing into an
    /// explicit RGBA context avoids guessing the provider's channel order.
    func channelTotals(_ image: CGImage) -> ChannelTotals {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let context = CGContext(
                      data: base,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return ChannelTotals() }
        var totals = ChannelTotals()
        for index in stride(from: 0, to: pixels.count, by: 4) {
            totals.red += Double(pixels[index]) / 255
            totals.green += Double(pixels[index + 1]) / 255
            totals.blue += Double(pixels[index + 2]) / 255
            totals.alpha += Double(pixels[index + 3]) / 255
        }
        return totals
    }

    /// Alpha at three points a quarter of the way from each edge into every
    /// front face: far from that face's own strokes, so a filled facet would
    /// be near-opaque there while a hollow lattice only shows soft atmosphere.
    func interiorSamples(frame: AgentOrbFrame, image: CGImage) -> [CGFloat] {
        var samples: [CGFloat] = []
        for face in frame.faces {
            let first = face.points[0]
            let second = face.points[1]
            let third = face.points[2]
            for weights in [(0.5, 0.25, 0.25), (0.25, 0.5, 0.25), (0.25, 0.25, 0.5)] {
                let point = CGPoint(
                    x: first.x * weights.0 + second.x * weights.1 + third.x * weights.2,
                    y: first.y * weights.0 + second.y * weights.1 + third.y * weights.2
                )
                let sampleX = min(max(Int(point.x.rounded()), 0), image.width - 1)
                let sampleY = min(max(Int(point.y.rounded()), 0), image.height - 1)
                samples.append(
                    alpha(image, sampleX: sampleX, sampleY: sampleY)
                )
            }
        }
        return samples
    }
}
