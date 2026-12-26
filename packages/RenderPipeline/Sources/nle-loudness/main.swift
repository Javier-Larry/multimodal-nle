import Foundation
import RenderPipeline

/// Measures EBU R128 loudness and true peak of an audio or video file.
@main
struct LoudnessCommand {
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard let path = argumentValue("--input", in: arguments)
                ?? arguments.first(where: { !$0.hasPrefix("--") })
            else {
                throw CommandError.missingInput
            }
            let url = URL(fileURLWithPath: path)
            let report = try await LoudnessAnalyzer.analyze(url: url)
            let formatter = NumberFormatter()
            formatter.maximumFractionDigits = 2
            formatter.minimumFractionDigits = 2
            func format(_ value: Double, _ unit: String) -> String {
                guard value.isFinite else { return "undefined" }
                return "\(formatter.string(from: NSNumber(value: value)) ?? "\(value)") \(unit)"
            }
            print("input: \(url.path)")
            print("format: \(Int(report.sampleRate)) Hz, \(report.channelCount) ch, \(format(report.durationSeconds, "s"))")
            print("integrated: \(format(report.integratedLoudness, "LUFS"))")
            print("momentary max: \(format(report.momentaryMax, "LUFS"))")
            print("short-term max: \(format(report.shortTermMax, "LUFS"))")
            if let range = report.loudnessRange {
                print("loudness range: \(format(range, "LU"))")
            } else {
                print("loudness range: undefined")
            }
            print("true peak: \(format(report.truePeak, "dBTP"))")
            print("sample peak: \(format(report.samplePeak, "dBFS"))")
            if let target = argumentValue("--target", in: arguments).flatMap(Double.init) {
                if let gain = report.gain(toTarget: target) {
                    print(String(format: "gain to %.1f LUFS: %+.2f dB", target, gain))
                }
            }
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func argumentValue(
        _ name: String,
        in arguments: [String]
    ) -> String? {
        guard let index = arguments.firstIndex(of: name),
              index + 1 < arguments.count
        else {
            return nil
        }
        return arguments[index + 1]
    }
}

enum CommandError: Error, CustomStringConvertible {
    case missingInput

    var description: String {
        switch self {
        case .missingInput:
            "usage: nle-loudness --input <audio-or-video> [--target -14]"
        }
    }
}
