// swiftlint:disable file_length function_body_length identifier_name large_tuple type_body_length
import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import Testing
@testable import RenderPipeline

// MARK: - Fixtures

/// Synthetic Lottie animation (400x300, 30 fps, 60 frames) exercising every
/// supported feature: animated rect/ellipse/bezier path, fill, stroke, a
/// fill+stroke badge, trim path keyframes, a layer opacity keyframe, a
/// moving precomposition, a solid layer, a null layer and an ignored layer.
private let syntheticLottieJSON = """
{
  "v": "5.7.4",
  "nm": "Lottie Test",
  "fr": 30,
  "ip": 0,
  "op": 60,
  "w": 400,
  "h": 300,
  "assets": [
    {
      "id": "comp_0",
      "nm": "Inner",
      "w": 40,
      "h": 40,
      "layers": [
        {
          "ty": 4, "nm": "Comp Rect", "ind": 1, "st": 0, "ip": 0, "op": 60,
          "ks": {
            "a": {"a": 0, "k": [0, 0]}, "p": {"a": 0, "k": [0, 0]},
            "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}
          },
          "shapes": [
            {
              "ty": "gr", "nm": "Red",
              "it": [
                {"ty": "rc", "nm": "R", "d": 1, "p": {"a": 0, "k": [0, 0]},
                 "s": {"a": 0, "k": [40, 40]}, "r": {"a": 0, "k": 0}},
                {"ty": "fl", "nm": "Red Fill", "c": {"a": 0, "k": [1, 0, 0, 1]},
                 "o": {"a": 0, "k": 100}, "r": 1},
                {"ty": "tr", "p": {"a": 0, "k": [20, 20]}, "a": {"a": 0, "k": [0, 0]},
                 "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}}
              ]
            }
          ]
        }
      ]
    }
  ],
  "layers": [
    {
      "ty": 4, "nm": "Animated Shapes", "ind": 1, "st": 0, "ip": 0, "op": 60,
      "ks": {
        "a": {"a": 0, "k": [0, 0]}, "p": {"a": 0, "k": [0, 0]},
        "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0},
        "o": {"a": 1, "k": [
          {"t": 0, "s": [100], "o": {"x": [0.167], "y": [0.167]},
           "i": {"x": [0.833], "y": [0.833]}},
          {"t": 15, "s": [100], "o": {"x": [0.167], "y": [0.167]},
           "i": {"x": [0.833], "y": [0.833]}},
          {"t": 30, "s": [0]}
        ]}
      },
      "shapes": [
        {
          "ty": "gr", "nm": "Animated Rect",
          "it": [
            {"ty": "rc", "nm": "Rect", "d": 1, "p": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}},
            {"ty": "fl", "nm": "Blue Fill", "c": {"a": 0, "k": [0.16, 0.32, 0.61, 1]},
             "o": {"a": 0, "k": 100}, "r": 1},
            {"ty": "tr", "p": {"a": 0, "k": [100, 150]}, "a": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}}
          ]
        },
        {
          "ty": "gr", "nm": "Ellipse Ring",
          "it": [
            {"ty": "el", "nm": "Ring", "d": 1, "p": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [60, 60]}},
            {"ty": "st", "nm": "Green Stroke", "c": {"a": 0, "k": [0.2, 0.78, 0.35, 1]},
             "o": {"a": 0, "k": 100}, "w": {"a": 0, "k": 6}, "lc": 2, "lj": 2, "ml": 4},
            {"ty": "tr", "p": {"a": 0, "k": [300, 80]}, "a": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}}
          ]
        },
        {
          "ty": "gr", "nm": "Trim Line",
          "it": [
            {"ty": "sh", "nm": "Line", "d": 1,
             "ks": {"a": 0, "k": {
               "i": [[0, 0], [0, 0]], "o": [[0, 0], [0, 0]],
               "v": [[40, 260], [360, 260]], "c": false
             }}},
            {"ty": "st", "nm": "Orange Stroke", "c": {"a": 0, "k": [1, 0.6, 0.1, 1]},
             "o": {"a": 0, "k": 100}, "w": {"a": 0, "k": 8}, "lc": 2, "lj": 2, "ml": 4},
            {"ty": "tm", "nm": "Trim", "s": {"a": 0, "k": 0},
             "e": {"a": 1, "k": [
               {"t": 0, "s": [100], "o": {"x": [0.167], "y": [0.167]},
                "i": {"x": [0.833], "y": [0.833]}},
               {"t": 15, "s": [25]}
             ]},
             "o": {"a": 0, "k": 0}, "m": 1},
            {"ty": "tr", "p": {"a": 0, "k": [0, 0]}, "a": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}}
          ]
        },
        {
          "ty": "gr", "nm": "Badge",
          "it": [
            {"ty": "el", "nm": "Badge Disc", "d": 1, "p": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [40, 40]}},
            {"ty": "fl", "nm": "Badge Fill", "c": {"a": 0, "k": [1, 0.85, 0.2, 1]},
             "o": {"a": 0, "k": 100}, "r": 1},
            {"ty": "st", "nm": "Badge Stroke", "c": {"a": 0, "k": [0.05, 0.05, 0.08, 1]},
             "o": {"a": 0, "k": 100}, "w": {"a": 0, "k": 4}, "lc": 2, "lj": 2, "ml": 4},
            {"ty": "tr", "p": {"a": 0, "k": [80, 60]}, "a": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}}
          ]
        }
      ]
    },
    {
      "ty": 0, "nm": "Moving Precomp", "ind": 2, "refId": "comp_0", "w": 40, "h": 40,
      "st": 0, "ip": 0, "op": 60,
      "ks": {
        "a": {"a": 0, "k": [0, 0]},
        "p": {"a": 1, "k": [
          {"t": 0, "s": [200, 150], "o": {"x": [0.167, 0.167], "y": [0.167, 0.167]},
           "i": {"x": [0.833, 0.833], "y": [0.833, 0.833]}},
          {"t": 30, "s": [260, 150]}
        ]},
        "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}
      }
    },
    {
      "ty": 1, "nm": "Backdrop", "ind": 3, "sc": "#0a1e3c", "sw": 400, "sh": 300,
      "st": 0, "ip": 0, "op": 60,
      "ks": {
        "a": {"a": 0, "k": [0, 0]}, "p": {"a": 0, "k": [0, 0]},
        "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 31}
      }
    },
    {
      "ty": 3, "nm": "Controller", "ind": 4, "st": 0, "ip": 0, "op": 60,
      "ks": {
        "a": {"a": 0, "k": [0, 0]}, "p": {"a": 0, "k": [20, 30]},
        "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}
      }
    },
    {
      "ty": 99, "nm": "Ignored", "ind": 5, "st": 0, "ip": 0, "op": 60,
      "ks": {
        "a": {"a": 0, "k": [0, 0]}, "p": {"a": 0, "k": [0, 0]},
        "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}
      }
    }
  ]
}
"""

/// A closed curved path used to verify tangents and flattening.
private let curvedPathJSON = """
{
  "w": 400, "h": 300, "fr": 30, "ip": 0, "op": 30,
  "layers": [
    {
      "ty": 4, "nm": "Curve", "ind": 1, "st": 0, "ip": 0, "op": 30,
      "ks": {
        "a": {"a": 0, "k": [0, 0]}, "p": {"a": 0, "k": [0, 0]},
        "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}
      },
      "shapes": [
        {
          "ty": "gr", "nm": "Curve Group",
          "it": [
            {"ty": "sh", "nm": "Curve", "d": 1,
             "ks": {"a": 0, "k": {
               "i": [[0, 0], [-40, 0], [0, 0]],
               "o": [[40, 0], [0, 0], [0, 0]],
               "v": [[100, 200], [300, 100], [300, 200]], "c": true
             }}},
            {"ty": "fl", "nm": "Fill", "c": {"a": 0, "k": [0.2, 0.4, 0.9, 1]},
             "o": {"a": 0, "k": 100}, "r": 1},
            {"ty": "tr", "p": {"a": 0, "k": [0, 0]}, "a": {"a": 0, "k": [0, 0]},
             "s": {"a": 0, "k": [100, 100]}, "r": {"a": 0, "k": 0}, "o": {"a": 0, "k": 100}}
          ]
        }
      ]
    }
  ]
}
"""

private func syntheticDocument() throws -> LottieDocument {
    try LottieDocument(json: syntheticLottieJSON)
}

// MARK: - Pixel helpers

private struct PixelInfo {
    let width: Int
    let height: Int
    let data: [UInt8]
}

private typealias RGBA = (r: Int, g: Int, b: Int, a: Int)

/// Re-draws any CGImage into a known premultiplied RGBA8 buffer so channels are
/// read without relying on the image's own layout.
private func pixels(of image: CGImage) throws -> PixelInfo {
    let width = image.width
    let height = image.height
    var data = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = data.withUnsafeMutableBytes { raw -> Bool in
        guard let base = raw.baseAddress,
              let context = CGContext(
                  data: base,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return false
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return true
    }
    #expect(drawn)
    return PixelInfo(width: width, height: height, data: data)
}

private func pixel(_ info: PixelInfo, x: Int, y: Int) -> RGBA {
    let offset = (y * info.width + x) * 4
    return (
        r: Int(info.data[offset]),
        g: Int(info.data[offset + 1]),
        b: Int(info.data[offset + 2]),
        a: Int(info.data[offset + 3])
    )
}

/// Sum of alpha over a rectangle, compared against `pixelCount * expected`.
private func alphaSum(_ info: PixelInfo, x: Int, y: Int, width: Int, height: Int) -> Int {
    var total = 0
    for row in y..<(y + height) {
        for column in x..<(x + width) {
            total += Int(info.data[(row * info.width + column) * 4 + 3])
        }
    }
    return total
}

/// Number of pixels whose alpha or color differs noticeably between two frames.
private func changedPixelCount(_ lhs: PixelInfo, _ rhs: PixelInfo) -> Int {
    guard lhs.width == rhs.width, lhs.height == rhs.height else { return Int.max }
    var changed = 0
    for index in stride(from: 0, to: lhs.data.count, by: 4) {
        var differs = false
        for channel in 0..<4 where abs(Int(lhs.data[index + channel]) - Int(rhs.data[index + channel])) > 10 {
            differs = true
        }
        if differs { changed += 1 }
    }
    return changed
}

private func opaquePixelCount(_ info: PixelInfo) -> Int {
    var count = 0
    for index in stride(from: 3, to: info.data.count, by: 4) where info.data[index] > 240 {
        count += 1
    }
    return count
}

// MARK: - Model helpers

private func shapeGroup(_ index: Int, in layer: LottieLayer) -> LottieShapeGroup? {
    guard index < layer.shapes.count, case .group(let group) = layer.shapes[index] else { return nil }
    return group
}

private func firstRectangle(in group: LottieShapeGroup) -> LottieRectangle? {
    for item in group.items {
        if case .rectangle(let rectangle) = item { return rectangle }
    }
    return nil
}

private func firstEllipse(in group: LottieShapeGroup) -> LottieEllipse? {
    for item in group.items {
        if case .ellipse(let ellipse) = item { return ellipse }
    }
    return nil
}

private func firstPath(in group: LottieShapeGroup) -> LottiePathShape? {
    for item in group.items {
        if case .path(let path) = item { return path }
    }
    return nil
}

private func firstFill(in group: LottieShapeGroup) -> LottieFill? {
    for item in group.items {
        if case .fill(let fill) = item { return fill }
    }
    return nil
}

private func firstStroke(in group: LottieShapeGroup) -> LottieStroke? {
    for item in group.items {
        if case .stroke(let stroke) = item { return stroke }
    }
    return nil
}

private func firstTrim(in group: LottieShapeGroup) -> LottieTrimPath? {
    for item in group.items {
        if case .trim(let trim) = item { return trim }
    }
    return nil
}

private func errorThrown<T>(_ body: () throws -> T) -> LottieError? {
    do {
        _ = try body()
        return nil
    } catch let error as LottieError {
        return error
    } catch {
        return nil
    }
}

private func exportError(
    _ exporter: LottieExporter,
    _ document: LottieDocument,
    _ options: LottieExportOptions
) async -> LottieError? {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("lottie-invalid-\(UUID().uuidString).mov")
    defer { try? FileManager.default.removeItem(at: url) }
    do {
        _ = try await exporter.export(document, to: url, options: options)
        return nil
    } catch {
        #expect(!FileManager.default.fileExists(atPath: url.path))
        return error
    }
}

// MARK: - Parsing

@Suite("Lottie")
struct LottieTests {
    @Test("parses dimensions, frame rate, duration, layers and asset references")
    func parsesSyntheticDocument() throws {
        let document = try syntheticDocument()
        #expect(document.name == "Lottie Test")
        #expect(document.width == 400)
        #expect(document.height == 300)
        #expect(document.frameRate == 30)
        #expect(document.inPoint == 0)
        #expect(document.outPoint == 60)
        #expect(document.durationFrames == 60)
        #expect(document.frameCount == 60)
        #expect(abs(document.duration - 2.0) < 1e-12)
        #expect(document.layers.count == 5)
        #expect(document.assets.count == 1)

        // Shape layer: groups, shapes and styles in source order.
        let shapeLayer = document.layers[0]
        #expect(shapeLayer.name == "Animated Shapes")
        #expect(shapeLayer.kind == .shape)
        #expect(shapeLayer.inPoint == 0)
        #expect(shapeLayer.outPoint == 60)
        #expect(shapeLayer.startTime == 0)
        #expect(shapeLayer.hidden == false)
        #expect(shapeLayer.shapes.count == 4)

        let rectangleGroup = try #require(shapeGroup(0, in: shapeLayer))
        #expect(rectangleGroup.name == "Animated Rect")
        #expect(rectangleGroup.items.count == 2)
        let rectangle = try #require(firstRectangle(in: rectangleGroup))
        #expect(rectangle.size.staticValue == [100, 100])
        #expect(rectangle.position.staticValue == [0, 0])
        #expect(rectangle.roundness.staticValue == [0])
        #expect(rectangle.reversed == false)
        let blueFill = try #require(firstFill(in: rectangleGroup))
        #expect(blueFill.color.staticValue == [0.16, 0.32, 0.61, 1])
        #expect(blueFill.opacity.staticValue == [100])
        #expect(blueFill.evenOdd == false)
        #expect(rectangleGroup.transform.position.staticValue == [100, 150])
        #expect(rectangleGroup.transform.opacity.staticValue == [100])
        #expect(firstStroke(in: rectangleGroup) == nil)

        let ellipseGroup = try #require(shapeGroup(1, in: shapeLayer))
        #expect(ellipseGroup.name == "Ellipse Ring")
        let ellipse = try #require(firstEllipse(in: ellipseGroup))
        #expect(ellipse.size.staticValue == [60, 60])
        #expect(ellipse.position.staticValue == [0, 0])
        #expect(ellipse.reversed == false)
        let greenStroke = try #require(firstStroke(in: ellipseGroup))
        #expect(greenStroke.color.staticValue == [0.2, 0.78, 0.35, 1])
        #expect(greenStroke.width.staticValue == [6])
        #expect(greenStroke.opacity.staticValue == [100])
        #expect(greenStroke.lineCap == .round)
        #expect(greenStroke.lineJoin == .round)
        #expect(greenStroke.miterLimit == 4)
        #expect(ellipseGroup.transform.position.staticValue == [300, 80])
        #expect(firstFill(in: ellipseGroup) == nil)

        let trimGroup = try #require(shapeGroup(2, in: shapeLayer))
        #expect(trimGroup.name == "Trim Line")
        let linePath = try #require(firstPath(in: trimGroup))
        #expect(linePath.path.vertices == [LottiePoint(x: 40, y: 260), LottiePoint(x: 360, y: 260)])
        #expect(linePath.path.closed == false)
        #expect(linePath.path.inTangents == [LottiePoint(x: 0, y: 0), LottiePoint(x: 0, y: 0)])
        let orangeStroke = try #require(firstStroke(in: trimGroup))
        #expect(orangeStroke.width.staticValue == [8])
        #expect(orangeStroke.color.staticValue == [1, 0.6, 0.1, 1])
        let trim = try #require(firstTrim(in: trimGroup))
        #expect(trim.start.staticValue == [0])
        #expect(trim.end.isAnimated)
        #expect(trim.offset.staticValue == [0])
        #expect(trim.mode == .parallel)

        let badgeGroup = try #require(shapeGroup(3, in: shapeLayer))
        #expect(try #require(firstFill(in: badgeGroup)).color.staticValue == [1, 0.85, 0.2, 1])
        #expect(try #require(firstStroke(in: badgeGroup)).width.staticValue == [4])
        // Fill items precede the stroke item, and both are present.
        let badgeItemOrder = badgeGroup.items.map { item -> String in
            switch item {
            case .ellipse: return "ellipse"
            case .fill: return "fill"
            case .stroke: return "stroke"
            default: return "other"
            }
        }
        #expect(badgeItemOrder == ["ellipse", "fill", "stroke"])
    }

    @Test("parses keyframed transform, opacity and trim path values with easing")
    func parsesKeyframes() throws {
        let document = try syntheticDocument()
        let shapeLayer = document.layers[0]
        let opacity = shapeLayer.transform.opacity
        #expect(opacity.isAnimated)
        #expect(opacity.keyframes.count == 3)
        #expect(opacity.keyframes.map(\.frame) == [0, 15, 30])
        #expect(opacity.value(atFrame: 0) == [100])
        #expect(opacity.value(atFrame: 15) == [100])
        #expect(abs(opacity.value(atFrame: 20)[0] - 66.666) < 0.01)
        #expect(opacity.value(atFrame: 30) == [0])
        #expect(opacity.value(atFrame: 45) == [0])
        #expect(opacity.keyframes[0].easing?.outX == [0.167])
        #expect(opacity.keyframes[0].easing?.inY == [0.833])
        #expect(opacity.keyframes[2].easing == nil)

        // Static transform components still expose constant values.
        #expect(shapeLayer.transform.position.staticValue == [0, 0])
        #expect(shapeLayer.transform.anchor.staticValue == [0, 0])
        #expect(shapeLayer.transform.scale.staticValue == [100, 100])
        #expect(shapeLayer.transform.rotation.staticValue == [0])

        let trimGroup = try #require(shapeGroup(2, in: shapeLayer))
        let trim = try #require(firstTrim(in: trimGroup))
        #expect(trim.end.value(atFrame: 0) == [100])
        #expect(abs(trim.end.value(atFrame: 10)[0] - 50) < 1e-9)
        #expect(trim.end.value(atFrame: 15) == [25])
        #expect(trim.end.value(atFrame: 40) == [25])

        let precomp = document.layers[1]
        let position = precomp.transform.position
        #expect(position.isAnimated)
        #expect(position.value(atFrame: 0) == [200, 150])
        #expect(position.value(atFrame: 15) == [230, 150])
        #expect(position.value(atFrame: 30) == [260, 150])
        #expect(position.value(atFrame: 60) == [260, 150])
        #expect(abs(position.value(atFrame: 10)[0] - 220) < 1e-9)
    }

    @Test("parses precomp, solid, null and unsupported layers plus assets")
    func parsesLayerKindsAndAssets() throws {
        let document = try syntheticDocument()
        let precompLayer = document.layers[1]
        #expect(precompLayer.kind == .precomposition)
        #expect(precompLayer.name == "Moving Precomp")
        #expect(precompLayer.refId == "comp_0")
        #expect(precompLayer.precompWidth == 40)
        #expect(precompLayer.precompHeight == 40)

        let solidLayer = document.layers[2]
        #expect(solidLayer.kind == .solid)
        #expect(solidLayer.name == "Backdrop")
        #expect(solidLayer.solidWidth == 400)
        #expect(solidLayer.solidHeight == 300)
        let solidColor = try #require(solidLayer.solidColor)
        #expect(abs(solidColor.red - 10.0 / 255.0) < 1e-9)
        #expect(abs(solidColor.green - 30.0 / 255.0) < 1e-9)
        #expect(abs(solidColor.blue - 60.0 / 255.0) < 1e-9)
        #expect(solidColor.alpha == 1)

        #expect(document.layers[3].kind == .null)
        #expect(document.layers[4].kind == .other(99))

        let asset = try #require(document.asset(id: "comp_0"))
        #expect(document.asset(id: "missing") == nil)
        #expect(asset.isPrecomposition)
        #expect(asset.width == 40)
        #expect(asset.height == 40)
        #expect(asset.layers.count == 1)
        let innerLayer = try #require(asset.layers.first)
        #expect(innerLayer.kind == .shape)
        #expect(innerLayer.shapes.count == 1)
        let innerGroup = try #require(shapeGroup(0, in: innerLayer))
        #expect(try #require(firstRectangle(in: innerGroup)).size.staticValue == [40, 40])
        let innerFill = try #require(firstFill(in: innerGroup))
        #expect(innerFill.color.staticValue == [1, 0, 0, 1])
        #expect(innerGroup.transform.position.staticValue == [20, 20])
    }

    @Test("parses bezier tangents, closed paths and flattens curves")
    func parsesCurvedPath() throws {
        let document = try LottieDocument(json: curvedPathJSON)
        let layer = try #require(document.layers.first)
        let group = try #require(shapeGroup(0, in: layer))
        let shape = try #require(firstPath(in: group))
        #expect(shape.name == "Curve")
        #expect(shape.path.vertices == [
            LottiePoint(x: 100, y: 200),
            LottiePoint(x: 300, y: 100),
            LottiePoint(x: 300, y: 200)
        ])
        #expect(shape.path.inTangents[1] == LottiePoint(x: -40, y: 0))
        #expect(shape.path.outTangents[0] == LottiePoint(x: 40, y: 0))
        #expect(shape.path.closed)
        // The first edge bows to the right of its straight chord: the sample at
        // t = 0.25 of the cubic sits at (142.5, 184.375), while the chord at
        // y = 184.375 has x = 131.25.
        let contours = LottieGeometry.path(shape.path, reversed: false)
        let contour = try #require(contours.first)
        #expect(contour.closed)
        #expect(contour.points.count > 16)
        let bowed = contour.points.contains { point in
            abs(Double(point.x) - 142.5) < 0.01 && abs(Double(point.y) - 184.375) < 0.01
        }
        #expect(bowed)
        let straightSample = contour.points.contains { point in
            abs(Double(point.y) - 184.375) < 0.01 && Double(point.x) <= 131.5
        }
        #expect(!straightSample)

        let renderer = LottieRenderer()
        let info = try pixels(of: renderer.renderFrame(of: document, atFrame: 0))
        #expect(info.width == 400 && info.height == 300)
        // Inside the filled curve, outside it, and inside the triangle body.
        #expect(pixel(info, x: 230, y: 180).a > 240)
        #expect(pixel(info, x: 230, y: 180).b > pixel(info, x: 230, y: 180).r)
        #expect(pixel(info, x: 120, y: 180).a == 0)
        #expect(pixel(info, x: 280, y: 130).a > 240)
        #expect(pixel(info, x: 90, y: 100).a == 0)
    }

    @Test("evaluates cubic-bezier easing, hold keyframes and split-dimension positions")
    func evaluatesPropertyValues() throws {
        let eased = LottieProperty(keyframes: [
            LottieKeyframe(frame: 0, value: [0], easing: LottieEasing(outX: [0], outY: [0], inX: [0.2], inY: [1])),
            LottieKeyframe(frame: 10, value: [100])
        ])
        #expect(eased.isAnimated)
        let midway = eased.value(atFrame: 5)[0]
        // cubic-bezier(0, 0, 0.2, 1) is front-loaded: ~84% at the halfway time.
        #expect(midway > 75 && midway < 92)
        #expect(eased.value(atFrame: 0) == [0])
        #expect(eased.value(atFrame: 10) == [100])
        #expect(eased.value(atFrame: 50) == [100])
        #expect(eased.value(atFrame: -5) == [0])

        let linear = LottieProperty(keyframes: [
            LottieKeyframe(frame: 0, value: [0]),
            LottieKeyframe(frame: 10, value: [100])
        ])
        #expect(abs(linear.value(atFrame: 5)[0] - 50) < 1e-9)

        let hold = LottieProperty(keyframes: [
            LottieKeyframe(frame: 0, value: [0], hold: true),
            LottieKeyframe(frame: 10, value: [100])
        ])
        #expect(hold.value(atFrame: 9.999)[0] == 0)
        #expect(hold.value(atFrame: 10)[0] == 100)

        // Legacy bodymovin form: final value only present as `e` on the keyframe.
        let legacy = LottieProperty(keyframes: [
            LottieKeyframe(frame: 0, value: [0], endValue: [80]),
            LottieKeyframe(frame: 10, value: [80])
        ])
        #expect(abs(legacy.value(atFrame: 5)[0] - 40) < 1e-9)
        #expect(legacy.value(atFrame: 20) == [80])

        let split = LottieProperty.combined(
            x: LottieProperty(keyframes: [
                LottieKeyframe(frame: 0, value: [0]),
                LottieKeyframe(frame: 10, value: [100])
            ]),
            y: LottieProperty(keyframes: [
                LottieKeyframe(frame: 0, value: [0]),
                LottieKeyframe(frame: 5, value: [50]),
                LottieKeyframe(frame: 10, value: [0])
            ])
        )
        #expect(split.value(atFrame: 0) == [0, 0])
        #expect(split.value(atFrame: 5) == [50, 50])
        #expect(split.value(atFrame: 10) == [100, 0])
        #expect(split.value(atFrame: 2.5)[0] == 25)
        #expect(split.value(atFrame: 2.5)[1] == 25)
    }

    @Test("rejects invalid JSON and malformed documents with typed errors")
    func rejectsInvalidDocuments() throws {
        let invalidJSON = errorThrown { try LottieDocument(json: "not json") }
        guard case .invalidJSON? = invalidJSON else {
            Issue.record("expected invalidJSON, got \(String(describing: invalidJSON))")
            return
        }
        let truncated = errorThrown { try LottieDocument(json: "{\"w\": 100, \"h\":") }
        guard case .invalidJSON? = truncated else {
            Issue.record("expected invalidJSON, got \(String(describing: truncated))")
            return
        }
        let arrayRoot = errorThrown { try LottieDocument(json: "[1, 2, 3]") }
        guard case .invalidJSON? = arrayRoot else {
            Issue.record("expected invalidJSON, got \(String(describing: arrayRoot))")
            return
        }
        let badData = errorThrown { try LottieParser.parse(data: Data([0xFF, 0xFE, 0x00])) }
        guard case .invalidJSON? = badData else {
            Issue.record("expected invalidJSON, got \(String(describing: badData))")
            return
        }

        let malformed: [(String, String)] = [
            ("missing height", "{\"w\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, \"layers\": []}"),
            ("zero width", "{\"w\": 0, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, \"layers\": []}"),
            ("zero frame rate", "{\"w\": 100, \"h\": 100, \"fr\": 0, \"ip\": 0, \"op\": 10, \"layers\": []}"),
            ("negative frame rate", "{\"w\": 100, \"h\": 100, \"fr\": -30, \"ip\": 0, \"op\": 10, \"layers\": []}"),
            ("op not after ip", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 10, \"op\": 10, \"layers\": []}"),
            ("boolean width", "{\"w\": true, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, \"layers\": []}"),
            ("missing layers", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10}"),
            ("layers not an array", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, \"layers\": {}}"),
            ("layer without type", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, \"layers\": [{\"ip\": 0, \"op\": 10}]}"),
            ("layer op before ip", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, "
                + "\"layers\": [{\"ty\": 4, \"ip\": 8, \"op\": 4, \"ks\": {}}]}"),
            ("non-numeric keyframe value", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, "
                + "\"layers\": [{\"ty\": 4, \"ip\": 0, \"op\": 10, \"ks\": {\"p\": {\"a\": 0, \"k\": \"left\"}}}]}"),
            ("animated property without keyframes", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, "
                + "\"layers\": [{\"ty\": 4, \"ip\": 0, \"op\": 10, \"ks\": {\"o\": {\"a\": 1, \"k\": []}}}]}"),
            ("keyframe without time", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, "
                + "\"layers\": [{\"ty\": 4, \"ip\": 0, \"op\": 10, \"ks\": {\"o\": {\"a\": 1, \"k\": [{\"s\": [0]}]}}}]}"),
            ("precomp without refId", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, "
                + "\"layers\": [{\"ty\": 0, \"ip\": 0, \"op\": 10, \"ks\": {}}]}"),
            ("solid without color", "{\"w\": 100, \"h\": 100, \"fr\": 30, \"ip\": 0, \"op\": 10, "
                + "\"layers\": [{\"ty\": 1, \"ip\": 0, \"op\": 10, \"sc\": \"nope\", \"sw\": 10, \"sh\": 10}]}")
        ]
        for (name, json) in malformed {
            let error = errorThrown { try LottieDocument(json: json) }
            guard case .invalidDocument? = error else {
                Issue.record("\(name): expected invalidDocument, got \(String(describing: error))")
                continue
            }
        }

        // Missing precomposition asset is a typed error at decode time.
        let missingJSON = """
        {"w": 100, "h": 100, "fr": 30, "ip": 0, "op": 10, "layers": [
          {"ty": 0, "refId": "nope", "w": 10, "h": 10, "ip": 0, "op": 10, "ks": {}}
        ]}
        """
        let missingError = errorThrown { try LottieDocument(json: missingJSON) }
        #expect(missingError == .missingAsset("nope"))

        // Cycles are reported when rasterizing, naming the offending asset.
        let cyclicJSON = """
        {"w": 100, "h": 100, "fr": 30, "ip": 0, "op": 10, "assets": [
          {"id": "comp_a", "layers": [
            {"ty": 0, "refId": "comp_b", "w": 100, "h": 100, "ip": 0, "op": 10, "ks": {}}
          ]},
          {"id": "comp_b", "layers": [
            {"ty": 0, "refId": "comp_a", "w": 100, "h": 100, "ip": 0, "op": 10, "ks": {}}
          ]}
        ], "layers": [
          {"ty": 0, "refId": "comp_a", "w": 100, "h": 100, "ip": 0, "op": 10, "ks": {}}
        ]}
        """
        let cyclicDocument = try LottieDocument(json: cyclicJSON)
        let renderer = LottieRenderer()
        let cycleError = errorThrown { try renderer.renderFrame(of: cyclicDocument, atFrame: 0) }
        guard case .cyclicPrecomposition(let refId)? = cycleError else {
            Issue.record("expected cyclicPrecomposition, got \(String(describing: cycleError))")
            return
        }
        #expect(refId == "comp_a")
    }

    @Test("validates render sizes, frames and unreadable files")
    func validatesRenderInputs() throws {
        let document = try syntheticDocument()
        let renderer = LottieRenderer()
        #expect(errorThrown {
            try renderer.renderFrame(of: document, atFrame: 0, size: CGSize(width: 0, height: 100))
        } == .invalidRenderSize)
        #expect(errorThrown {
            try renderer.renderFrame(of: document, atFrame: 0, size: CGSize(width: 9000, height: 100))
        } == .invalidRenderSize)
        #expect(errorThrown {
            try renderer.renderFrame(of: document, atFrame: 0, size: CGSize(width: 100, height: -5))
        } == .invalidRenderSize)
        #expect(errorThrown {
            try renderer.renderFrame(of: document, atFrame: 0, size: CGSize(width: CGFloat.nan, height: 100))
        } == .invalidRenderSize)
        #expect(errorThrown {
            try renderer.renderFrame(of: document, atFrame: .nan)
        } == .invalidFrame)
        #expect(errorThrown {
            try renderer.renderFrame(of: document, atFrame: .infinity)
        } == .invalidFrame)
        #expect(errorThrown {
            try renderer.renderFrame(of: document, atTime: .nan)
        } == .invalidFrame)

        let missingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lottie-missing-\(UUID().uuidString).json")
        let readError = errorThrown { try LottieDocument(contentsOf: missingURL) }
        #expect(readError == .cannotRead(missingURL.path))

        // Writing the fixture to disk loads it through the same parser.
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lottie-source-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }
        try Data(syntheticLottieJSON.utf8).write(to: fileURL)
        let loaded = try LottieDocument(contentsOf: fileURL)
        #expect(loaded == document)
    }

    // MARK: - Rasterization

    @Test("rasterizes non-empty transparent frames at frame 0 and mid animation")
    func rasterizesAnimatedFrames() throws {
        let document = try syntheticDocument()
        let renderer = LottieRenderer()
        let startImage = try renderer.renderFrame(of: document, atFrame: 0)
        let midImage = try renderer.renderFrame(of: document, atFrame: 15)
        let lateImage = try renderer.renderFrame(of: document, atFrame: 30)
        #expect(startImage.width == 400 && startImage.height == 300)
        #expect(midImage.width == 400 && midImage.height == 300)
        let start = try pixels(of: startImage)
        let mid = try pixels(of: midImage)
        let late = try pixels(of: lateImage)

        // Non-empty: thousands of opaque pixels (rect 100x100 + ring + trim + badge).
        #expect(opaquePixelCount(start) > 12_000)
        #expect(opaquePixelCount(mid) > 9_000)
        #expect(opaquePixelCount(late) > 1_500)

        // Transparent outside the drawn content: the top-right corner only has
        // the semi-transparent backdrop, the frame at `op` is fully clear.
        let corner = pixel(start, x: 390, y: 10)
        #expect(corner.a > 55 && corner.a < 110)
        let endImage = try renderer.renderFrame(of: document, atFrame: 60)
        let endInfo = try pixels(of: endImage)
        #expect(endInfo.data.allSatisfy { $0 == 0 })
        #expect(opaquePixelCount(endInfo) == 0)

        // Frames genuinely differ where layers animate.
        #expect(changedPixelCount(start, mid) > 1_000)
        #expect(changedPixelCount(start, late) > 1_000)
        #expect(changedPixelCount(mid, late) > 1_000)
        // Rendering is deterministic.
        let repeated = try pixels(of: renderer.renderFrame(of: document, atFrame: 15))
        #expect(repeated.data == mid.data)
    }

    @Test("renders rect fill, ellipse stroke, fill+stroke order and colors")
    func rendersShapesAndStyles() throws {
        let document = try syntheticDocument()
        let info = try pixels(of: LottieRenderer().renderFrame(of: document, atFrame: 0))

        // Animated rect (frame 0, layer opacity 100%): opaque blue fill.
        let rect = pixel(info, x: 100, y: 150)
        #expect(rect.a > 250)
        #expect(rect.b > rect.r + 60)
        #expect(rect.b > rect.g + 30)
        #expect(alphaSum(info, x: 90, y: 140, width: 20, height: 20) > 400 * 250)
        // Outside the rect, still inside the layer's bounds, only backdrop shows.
        let outsideRect = pixel(info, x: 20, y: 250)
        #expect(outsideRect.a > 55 && outsideRect.a < 110)

        // Ellipse ring: stroke only, interior stays transparent (backdrop).
        let ringTop = pixel(info, x: 300, y: 50)
        #expect(ringTop.a > 240)
        #expect(ringTop.g > 150)
        #expect(ringTop.g > ringTop.r + 60)
        let ringCenter = alphaSum(info, x: 295, y: 75, width: 10, height: 10)
        #expect(ringCenter > 100 * 50 && ringCenter < 100 * 110)

        // Badge: yellow fill with a dark stroke painted on top of it.
        let badgeCenter = pixel(info, x: 80, y: 60)
        #expect(badgeCenter.a > 240)
        #expect(badgeCenter.r > 200)
        #expect(badgeCenter.g > 160)
        #expect(badgeCenter.b < 120)
        let badgeRing = pixel(info, x: 80, y: 41)
        #expect(badgeRing.a > 200)
        #expect(badgeRing.r < 60)
        #expect(badgeRing.g < 60)
        #expect(badgeRing.b < 70)
    }

    @Test("layer opacity keyframes change frame alpha over time")
    func opacityKeyframesAnimate() throws {
        let document = try syntheticDocument()
        let renderer = LottieRenderer()
        let frame0 = try pixels(of: renderer.renderFrame(of: document, atFrame: 0))
        let frame20 = try pixels(of: renderer.renderFrame(of: document, atFrame: 20))
        let frame30 = try pixels(of: renderer.renderFrame(of: document, atFrame: 30))

        // Frame 0: layer at 100% → rect fill is opaque alpha.
        #expect(alphaSum(frame0, x: 90, y: 140, width: 20, height: 20) > 400 * 250)
        // Frame 20: layer at 66.67% over the 31%-alpha backdrop → ~0.77 alpha.
        let frame20Rect = alphaSum(frame20, x: 90, y: 140, width: 20, height: 20)
        #expect(frame20Rect > 400 * 170)
        #expect(frame20Rect < 400 * 220)
        // Frame 30: layer fully transparent → only the backdrop remains (~0.31).
        let frame30Rect = alphaSum(frame30, x: 90, y: 140, width: 20, height: 20)
        #expect(frame30Rect > 400 * 50)
        #expect(frame30Rect < 400 * 110)
        // At frame 30 the ellipse ring is gone; the backdrop shows through.
        let ringAt30 = pixel(frame30, x: 300, y: 50)
        #expect(ringAt30.a < 110)
        #expect(ringAt30.g < 60)
    }

    @Test("trim path end keyframes partially hide the stroked line")
    func trimPathPartiallyHidesShape() throws {
        let document = try syntheticDocument()
        let renderer = LottieRenderer()
        let frame0 = try pixels(of: renderer.renderFrame(of: document, atFrame: 0))
        let frame10 = try pixels(of: renderer.renderFrame(of: document, atFrame: 10))
        let frame15 = try pixels(of: renderer.renderFrame(of: document, atFrame: 15))

        // Frame 0: trim end 100% → the whole 320px line (x 40...360, y 260) is drawn.
        #expect(pixel(frame0, x: 300, y: 260).a > 240)
        #expect(pixel(frame0, x: 80, y: 260).a > 240)
        // Frame 10: trim end 50% → line covers x 40...200; the tail is hidden.
        #expect(pixel(frame10, x: 160, y: 260).a > 240)
        #expect(pixel(frame10, x: 300, y: 260).a < 120)
        #expect(pixel(frame10, x: 250, y: 260).a < 120)
        // Frame 15: trim end 25% → line covers x 40...120; only the head remains.
        let head = pixel(frame15, x: 80, y: 260)
        #expect(head.a > 240)
        #expect(head.r > 200)
        #expect(head.g > 120)
        #expect(head.b < 80)
        #expect(pixel(frame15, x: 160, y: 260).a < 120)
        #expect(pixel(frame15, x: 300, y: 260).a < 120)
        // The trim line is still partially visible while the layer fades at frame 20.
        let frame20 = try pixels(of: renderer.renderFrame(of: document, atFrame: 20))
        let fadedHead = pixel(frame20, x: 80, y: 260)
        #expect(fadedHead.a > 160 && fadedHead.a < 220)
        #expect(pixel(frame20, x: 160, y: 260).a < 120)
    }

    @Test("precomposition is looked up, clipped and animated by its layer position")
    func rendersMovingPrecomposition() throws {
        let document = try syntheticDocument()
        let renderer = LottieRenderer()
        let frame0 = try pixels(of: renderer.renderFrame(of: document, atFrame: 0))
        let frame15 = try pixels(of: renderer.renderFrame(of: document, atFrame: 15))
        let frame30 = try pixels(of: renderer.renderFrame(of: document, atFrame: 30))

        // Red 40x40 precomp rect starts at x 200...240 and moves to x 260...300.
        let start = pixel(frame0, x: 220, y: 170)
        #expect(start.a > 240)
        #expect(start.r > 230)
        #expect(start.g < 40)
        #expect(start.b < 40)
        #expect(pixel(frame0, x: 270, y: 170).a < 120)

        let mid = pixel(frame15, x: 250, y: 170)
        #expect(mid.a > 240)
        #expect(mid.r > 230)
        #expect(pixel(frame15, x: 220, y: 170).a < 120)
        #expect(pixel(frame15, x: 280, y: 170).a < 120)

        let end = pixel(frame30, x: 280, y: 170)
        #expect(end.a > 240)
        #expect(end.r > 230)
        #expect(pixel(frame30, x: 220, y: 170).a < 120)
    }

    @Test("aspect-fits into larger and smaller requested sizes")
    func aspectFitsRequestedSize() throws {
        let document = try syntheticDocument()
        let renderer = LottieRenderer()

        // 200x200 canvas: 400x300 comp scales by 0.5 and centers with 25px bars.
        let smallImage = try renderer.renderFrame(of: document, atFrame: 0, size: CGSize(width: 200, height: 200))
        #expect(smallImage.width == 200 && smallImage.height == 200)
        let small = try pixels(of: smallImage)
        let center = pixel(small, x: 50, y: 100)
        #expect(center.a > 240)
        #expect(center.b > center.r + 40)
        // Letterbox bars are fully transparent; the doc area starts at y = 25.
        #expect(pixel(small, x: 50, y: 10).a == 0)
        #expect(pixel(small, x: 50, y: 190).a == 0)
        let topInside = pixel(small, x: 2, y: 30)
        #expect(topInside.a > 50 && topInside.a < 110)

        // 800x600 canvas: 2x scale, document coordinates map 1:1 to doubled pixels.
        let largeImage = try renderer.renderFrame(of: document, atFrame: 0, size: CGSize(width: 800, height: 600))
        #expect(largeImage.width == 800 && largeImage.height == 600)
        let large = try pixels(of: largeImage)
        let largeCenter = pixel(large, x: 200, y: 300)
        #expect(largeCenter.a > 240)
        #expect(largeCenter.b > largeCenter.r + 40)
        // Trim line at doc y 260 maps to y 520; precomp red rect at doc (220, 170).
        #expect(pixel(large, x: 600, y: 520).a > 240)
        let largePrecomp = pixel(large, x: 440, y: 340)
        #expect(largePrecomp.a > 240 && largePrecomp.r > 230)
    }

    @Test("renderFrame(atTime:) maps seconds from the in point")
    func rendersByTime() throws {
        let document = try syntheticDocument()
        let renderer = LottieRenderer()
        let byTime = try pixels(of: renderer.renderFrame(of: document, atTime: 0.5))
        let byFrame = try pixels(of: renderer.renderFrame(of: document, atFrame: 15))
        #expect(byTime.data == byFrame.data)
        // 0.5s = frame 15: trim already at 25% and rect still fully opaque.
        #expect(pixel(byTime, x: 80, y: 260).a > 240)
        #expect(pixel(byTime, x: 160, y: 260).a < 120)
        #expect(pixel(byTime, x: 100, y: 150).a > 250)
    }

    @Test("layer start time offsets keyframes and layer in/out points gate visibility")
    func layerStartTimeAndVisibility() throws {
        let group = LottieShapeGroup(
            name: "Dot",
            items: [
                .rectangle(LottieRectangle(position: LottieProperty(constant: [0, 0]), size: LottieProperty(constant: [20, 20]))),
                .fill(LottieFill(color: LottieProperty(constant: [1, 0, 0, 1])))
            ],
            transform: LottieTransform(position: LottieProperty(constant: [10, 10]))
        )
        let layer = LottieLayer(
            name: "Mover",
            kind: .shape,
            startTime: 10,
            inPoint: 10,
            outPoint: 30,
            transform: LottieTransform(position: LottieProperty(keyframes: [
                LottieKeyframe(frame: 0, value: [0, 0]),
                LottieKeyframe(frame: 20, value: [100, 0])
            ])),
            shapes: [.group(group)]
        )
        let document = LottieDocument(width: 100, height: 100, frameRate: 30, inPoint: 0, outPoint: 40, layers: [layer])
        #expect(abs(document.duration - 40.0 / 30.0) < 1e-12)
        let renderer = LottieRenderer()

        // Before the layer's in point nothing is drawn.
        let before = try pixels(of: renderer.renderFrame(of: document, atFrame: 9))
        #expect(before.data.allSatisfy { $0 == 0 })
        // At frame 10 the layer local frame is 0 → position [0, 0] → rect at (0...20, 0...20).
        let start = try pixels(of: renderer.renderFrame(of: document, atFrame: 10))
        #expect(pixel(start, x: 10, y: 10).a > 240)
        #expect(pixel(start, x: 10, y: 10).r > 230)
        #expect(pixel(start, x: 60, y: 10).a == 0)
        // Frame 20 → local frame 10 → position [50, 0] → rect at (50...70, 0...20).
        let mid = try pixels(of: renderer.renderFrame(of: document, atFrame: 20))
        #expect(pixel(mid, x: 60, y: 10).a > 240)
        #expect(pixel(mid, x: 10, y: 10).a == 0)
        // At the out point the layer is no longer visible.
        let after = try pixels(of: renderer.renderFrame(of: document, atFrame: 30))
        #expect(after.data.allSatisfy { $0 == 0 })
    }

    // MARK: - Export

    @Test("export writes a transparent ProRes 4444 movie with expected duration and alpha")
    func exportsTransparentMovie() async throws {
        let document = try syntheticDocument()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lottie-export-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("synthetic.mov")

        let exportedURL = try await LottieExporter().export(document, to: url)
        #expect(exportedURL == url)
        #expect(FileManager.default.fileExists(atPath: url.path))

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - document.duration) < 0.05)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        #expect(tracks.count == 1)
        let track = try #require(tracks.first)
        let naturalSize = try await track.load(.naturalSize)
        #expect(naturalSize == CGSize(width: 400, height: 300))
        let descriptions = try await track.load(.formatDescriptions)
        let formatDescription = try #require(descriptions.first)
        #expect(CMFormatDescriptionGetMediaSubType(formatDescription) == kCMVideoCodecType_AppleProRes4444)

        // Decode the first frame: ProRes 4444 must keep the alpha channel, not
        // bake the transparent backdrop onto opaque black.
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let (firstImage, _) = try await generator.image(at: .zero)
        let first = try pixels(of: firstImage)
        #expect(first.width == 400 && first.height == 300)
        let backdrop = pixel(first, x: 10, y: 10)
        #expect(backdrop.a > 50 && backdrop.a < 110)
        let rect = pixel(first, x: 100, y: 150)
        #expect(rect.a > 235)
        #expect(rect.b > rect.r + 40)
        let precomp = pixel(first, x: 220, y: 170)
        #expect(precomp.a > 235)
        #expect(precomp.r > 210)
        #expect(precomp.g < 60)
        let corner = pixel(first, x: 390, y: 10)
        #expect(corner.a > 50 && corner.a < 110)

        // A mid-animation frame also decodes and keeps the animated rect opaque
        // at frame 15 while the trim line has shortened.
        let (midImage, _) = try await generator.image(at: CMTime(value: 15, timescale: 30))
        let mid = try pixels(of: midImage)
        #expect(alphaSum(mid, x: 90, y: 140, width: 20, height: 20) > 400 * 240)
        #expect(pixel(mid, x: 80, y: 260).a > 240)
        #expect(pixel(mid, x: 160, y: 260).a < 120)
    }

    @Test("export honors frame range, duration override and output size")
    func exportsRangeAndSize() async throws {
        let document = try syntheticDocument()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lottie-range-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("range.mov")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Pre-existing output is replaced rather than appended to.
        try Data("stale".utf8).write(to: url)

        let options = LottieExportOptions(width: 200, height: 150, startFrame: 15, duration: 0.5)
        let exportedURL = try await LottieExporter().export(document, to: url, options: options)
        #expect(exportedURL == url)

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - 0.5) < 0.05)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try #require(tracks.first)
        let naturalSize = try await track.load(.naturalSize)
        #expect(naturalSize == CGSize(width: 200, height: 150))

        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let (image, _) = try await generator.image(at: .zero)
        let info = try pixels(of: image)
        #expect(info.width == 200 && info.height == 150)
        // Output frame 0 samples composition frame 15 (startFrame): the rect is
        // still fully opaque and the trim line has already shrunk to 25%.
        #expect(pixel(info, x: 45, y: 70).a > 240)
        #expect(pixel(info, x: 30, y: 130).a > 240)
        #expect(pixel(info, x: 80, y: 130).a < 120)
        // 200x150 is exactly half of 400x300: no letterboxing, backdrop at edge.
        #expect(pixel(info, x: 5, y: 5).a > 50 && pixel(info, x: 5, y: 5).a < 110)
    }

    @Test("invalid export options fail with typed errors before creating a file")
    func validatesExportOptions() async throws {
        let document = try syntheticDocument()
        let exporter = LottieExporter()
        #expect(await exportError(exporter, document, LottieExportOptions(duration: 0)) == .invalidExportRange)
        #expect(await exportError(exporter, document, LottieExportOptions(duration: -1)) == .invalidExportRange)
        #expect(await exportError(exporter, document, LottieExportOptions(startFrame: 40, endFrame: 30)) == .invalidExportRange)
        #expect(await exportError(exporter, document, LottieExportOptions(startFrame: 40, endFrame: 40)) == .invalidExportRange)
        #expect(await exportError(exporter, document, LottieExportOptions(startFrame: .nan)) == .invalidExportRange)
        #expect(await exportError(exporter, document, LottieExportOptions(endFrame: .infinity)) == .invalidExportRange)
        #expect(await exportError(exporter, document, LottieExportOptions(frameRate: 0)) == .invalidExportRange)
        #expect(await exportError(exporter, document, LottieExportOptions(width: 0)) == .invalidRenderSize)
        #expect(await exportError(exporter, document, LottieExportOptions(height: 99_999)) == .invalidRenderSize)
        // A document with no duration is rejected as well.
        let empty = LottieDocument(width: 100, height: 100, frameRate: 30, inPoint: 0, outPoint: 0, layers: [])
        #expect(await exportError(exporter, empty, LottieExportOptions()) == .invalidExportRange)
    }
}
// swiftlint:enable file_length function_body_length identifier_name large_tuple type_body_length
