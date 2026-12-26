// swiftlint:disable function_body_length
import AutoEdit
import Foundation
import RenderPipeline
import TimelineCore

/// Renders an AI-style 3D text clip (SceneKit → ProRes 4444 `.mov`, transparent
/// alpha by default) from style keywords and writes an optional JSON report.
@main
struct Text3DCommand {
    @MainActor
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard let text = value("--text", in: arguments) else {
                throw Text3DCommandError.usage
            }
            guard let durationText = value("--duration", in: arguments),
                  let durationSeconds = Double(durationText)
            else {
                throw Text3DCommandError.invalid("duration")
            }
            let style = value("--style", in: arguments) ?? "科技感"
            let width = Int(value("--width", in: arguments) ?? "1280") ?? 1280
            let height = Int(value("--height", in: arguments) ?? "720") ?? 720
            let fps = Double(value("--fps", in: arguments) ?? "30") ?? 30
            let backgroundColor = try value("--background", in: arguments).map { raw in
                guard let color = Text3DColor(hex: raw) else {
                    throw Text3DCommandError.invalid("background color \(raw)")
                }
                return color
            }
            let accent = try value("--accent", in: arguments).map { raw in
                guard let color = Text3DColor(hex: raw) else {
                    throw Text3DCommandError.invalid("accent color \(raw)")
                }
                return color
            }
            let transparent = !arguments.contains("--solid") && backgroundColor == nil
            let outputPath = value("--output", in: arguments) ?? "text3d.mov"
            let outputURL = URL(fileURLWithPath: outputPath)
            let request = Text3DRequest(
                text: text,
                style: style,
                durationSeconds: durationSeconds,
                width: width,
                height: height,
                fps: fps,
                transparentBackground: transparent,
                backgroundColor: backgroundColor,
                accent: accent,
                fontName: value("--font", in: arguments)
            )
            let direction: Text3DDirection
            do {
                direction = try Text3DDirector().direct(request)
            } catch {
                throw Text3DCommandError.invalid("3D text spec (\(error))")
            }
            let url: URL
            do {
                url = try await Text3DRenderer().render(direction.spec, to: outputURL)
            } catch {
                throw Text3DCommandError.renderFailed("\(error)")
            }
            let spec = direction.spec
            let fpsValue = Double(spec.frameRate.num) / Double(spec.frameRate.den)
            let durationValue = Double(spec.duration.num) / Double(spec.duration.den)
            let report = Text3DReport(
                text: spec.text,
                style: style,
                presetName: direction.presetName,
                material: spec.material.rawValue,
                cameraMove: spec.cameraMove.rawValue,
                matchedKeywords: direction.matchedKeywords,
                summary: direction.summary,
                output: url.path,
                durationSeconds: durationValue,
                frameCount: spec.frameCount,
                width: spec.width,
                height: spec.height,
                fps: fpsValue,
                transparentBackground: spec.transparentBackground,
                backgroundColor: spec.backgroundColor.hexString,
                accent: spec.accent.hexString,
                extrusionDepth: spec.extrusionDepth,
                chamferRadius: spec.chamferRadius,
                glowIntensity: spec.glowIntensity
            )
            if let reportPath = value("--report", in: arguments) {
                let reportURL = URL(fileURLWithPath: reportPath)
                try FileManager.default.createDirectory(
                    at: reportURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(report).write(to: reportURL, options: .atomic)
            }
            print("preset: \(direction.presetName) — \(direction.summary)")
            if !direction.matchedKeywords.isEmpty {
                print("keywords: \(direction.matchedKeywords.joined(separator: ", "))")
            }
            print(
                "output: \(url.path) (\(spec.frameCount) frames, "
                    + "\(spec.width)x\(spec.height) @ \(String(format: "%.0f", fpsValue))fps)"
            )
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func value(_ name: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name),
              index + 1 < arguments.count
        else {
            return nil
        }
        return arguments[index + 1]
    }
}

struct Text3DReport: Codable {
    let text: String
    let style: String
    let presetName: String
    let material: String
    let cameraMove: String
    let matchedKeywords: [String]
    let summary: String
    let output: String
    let durationSeconds: Double
    let frameCount: Int
    let width: Int
    let height: Int
    let fps: Double
    let transparentBackground: Bool
    let backgroundColor: String
    let accent: String
    let extrusionDepth: Double
    let chamferRadius: Double
    let glowIntensity: Double
}

enum Text3DCommandError: Error, CustomStringConvertible {
    case usage
    case invalid(String)
    case renderFailed(String)

    var description: String {
        switch self {
        case .usage:
            return "usage: nle-text3d --text <text> --duration <seconds> "
                + "[--style <keywords>] [--width 1280] [--height 720] [--fps 30] "
                + "[--solid] [--background #RRGGBB] [--accent #RRGGBB] "
                + "[--font <name>] [--output out.mov] [--report report.json]"
        case let .invalid(detail):
            return "invalid \(detail)"
        case let .renderFailed(detail):
            return "render failed: \(detail)"
        }
    }
}

// swiftlint:enable function_body_length
