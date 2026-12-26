// swiftlint:disable function_body_length line_length
import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// Generates several AI-style creative edit concepts, compiles the best (or a
/// chosen) concept into a project, renders supplemental code-drawn clips, and
/// writes `.mnle` plus a JSON report.
@main
struct CreativeCommand {
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard
                let topic = value("--topic", in: arguments),
                let durationText = value("--duration", in: arguments),
                let durationSeconds = Double(durationText),
                durationSeconds > 0
            else {
                throw CommandError.usage
            }
            let assetPaths = (value("--assets", in: arguments) ?? "")
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let musicPath = value("--music", in: arguments)
            var urls = assetPaths.map { URL(fileURLWithPath: $0) }
            if let musicPath {
                urls.append(URL(fileURLWithPath: musicPath))
            }
            guard let duration = EditTime.time(seconds: durationSeconds, denominator: 1000),
                  duration > .zero
            else {
                throw CommandError.invalid("duration")
            }
            let catalog = try await MediaCatalog.load(urls: urls)
            let musicAssetID = musicPath.flatMap { path in
                catalog.assets.first { $0.url.path == URL(fileURLWithPath: path).path }?.id
            }
            let style = EditStyle(rawValue: value("--style", in: arguments) ?? "vlog") ?? .vlog
            let pacing = EditPacing(rawValue: value("--pacing", in: arguments) ?? "moderate") ?? .moderate
            let request = try CreativeRequest(
                topic: topic,
                tone: value("--tone", in: arguments) ?? "真诚、有节奏感",
                targetDuration: duration,
                style: style,
                pacing: pacing,
                platform: .horizontal16x9,
                musicAssetID: musicAssetID,
                maxConcepts: Int(value("--max-concepts", in: arguments) ?? "6") ?? 6,
                seed: UInt64(value("--seed", in: arguments) ?? "42") ?? 42
            )
            let director = CreativeDirector()
            let concepts = try director.concepts(request: request, catalog: catalog)
            guard !concepts.isEmpty else {
                throw CommandError.invalid("no concepts")
            }
            let selected = try selectConcept(
                from: concepts,
                selector: value("--concept", in: arguments)
            )
            let outputPath = value("--output", in: arguments)
                ?? "creative.mnle"
            let outputURL = URL(fileURLWithPath: outputPath)
            let clipsDirectory = value("--clips-dir", in: arguments).map {
                URL(fileURLWithPath: $0)
            } ?? outputURL.deletingLastPathComponent()
                .appendingPathComponent("creative-clips-\(selected.slug)")
            let result = try await director.compile(
                concept: selected,
                request: request,
                catalog: catalog,
                outputDirectory: clipsDirectory
            )
            let document = ProjectDocument(
                project: result.project,
                assetURLs: result.assetURLs
            )
            try ProjectDocumentStore.save(document, to: outputURL)
            let report = CreativeReport(
                request: CreativeReport.RequestSummary(
                    topic: request.topic,
                    durationSeconds: durationSeconds,
                    style: request.style.rawValue,
                    pacing: request.pacing.rawValue,
                    seed: request.seed
                ),
                concepts: concepts.map {
                    CreativeReport.ConceptSummary(
                        slug: $0.slug,
                        archetype: $0.archetype.rawValue,
                        title: $0.title,
                        logline: $0.logline,
                        hookLine: $0.hookLine,
                        score: $0.score,
                        beatCount: $0.beats.count,
                        generatedRatio: $0.score.generatedRatio
                    )
                },
                selectedSlug: selected.slug,
                beats: selected.beats.map {
                    CreativeReport.BeatSummary(
                        role: $0.role.rawValue,
                        durationSeconds: EditTime.seconds($0.duration),
                        assetID: $0.assetID?.description,
                        generatedKind: $0.generatedClip?.kind.rawValue,
                        textOverlay: $0.textOverlay,
                        motion: $0.motion.rawValue,
                        editNote: $0.editNote
                    )
                },
                renderedClips: result.renderedClipURLs.map(\.path),
                structural: CreativeReport.StructuralSummary(
                    evaluatorVersion: result.score.evaluatorVersion,
                    technicalPass: result.score.technicalPass,
                    pacingFit: result.score.pacingFit,
                    blueprintFit: result.score.blueprintFit,
                    musicSectionAlignment: result.score.musicSectionAlignment,
                    energyDensityFit: result.score.energyDensityFit,
                    findings: result.findings.map {
                        CreativeReport.FindingSummary(
                            severity: $0.severity.rawValue,
                            code: $0.code.rawValue,
                            message: $0.message
                        )
                    }
                )
            )
            if let reportPath = value("--report", in: arguments) {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(report)
                try data.write(
                    to: URL(fileURLWithPath: reportPath),
                    options: .atomic
                )
            }
            print("selected: \(selected.slug) — \(selected.title)")
            print("hook: \(selected.hookLine)")
            print("logline: \(selected.logline)")
            print("score: \(String(format: "%.3f", selected.score.overall))")
            if let fit = result.score.blueprintFit {
                print(String(format: "blueprint fit: %.2f", fit))
            }
            for finding in result.findings {
                print("finding: [\(finding.severity.rawValue)] \(finding.code.rawValue) — \(finding.message)")
            }
            print("project: \(outputPath) (\(result.concept.beats.count) beats, \(result.renderedClipURLs.count) generated clips)")
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func selectConcept(
        from concepts: [CreativeConcept],
        selector: String?
    ) throws -> CreativeConcept {
        guard let selector else {
            guard let first = concepts.first else {
                throw CommandError.invalid("concept")
            }
            return first
        }
        if let index = Int(selector), concepts.indices.contains(index) {
            return concepts[index]
        }
        guard let match = concepts.first(where: {
            $0.slug == selector || $0.archetype.rawValue == selector
        }) else {
            throw CommandError.invalid("concept selector \(selector)")
        }
        return match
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

struct CreativeReport: Codable {
    struct RequestSummary: Codable {
        let topic: String
        let durationSeconds: Double
        let style: String
        let pacing: String
        let seed: UInt64
    }

    struct ConceptSummary: Codable {
        let slug: String
        let archetype: String
        let title: String
        let logline: String
        let hookLine: String
        let score: CreativeScore
        let beatCount: Int
        let generatedRatio: Double
    }

    struct BeatSummary: Codable {
        let role: String
        let durationSeconds: Double
        let assetID: String?
        let generatedKind: String?
        let textOverlay: String?
        let motion: String
        let editNote: String
    }

    let request: RequestSummary
    let concepts: [ConceptSummary]
    let selectedSlug: String
    let beats: [BeatSummary]
    let renderedClips: [String]
    let structural: StructuralSummary?

    struct FindingSummary: Codable {
        let severity: String
        let code: String
        let message: String
    }

    struct StructuralSummary: Codable {
        let evaluatorVersion: Int
        let technicalPass: Bool
        let pacingFit: Double
        let blueprintFit: Double?
        let musicSectionAlignment: Double?
        let energyDensityFit: Double?
        let findings: [FindingSummary]
    }
}

enum CommandError: Error, CustomStringConvertible {
    case usage
    case invalid(String)

    var description: String {
        switch self {
        case .usage:
            "usage: nle-creative --topic <text> --duration <seconds> [--assets a,b] [--music file] [--style vlog|energetic|cinematic|documentary] [--pacing fastCut|moderate|slowBurn] [--concept index|slug|archetype] [--output out.mnle] [--report report.json] [--clips-dir dir] [--seed N]"
        case let .invalid(detail):
            "invalid \(detail)"
        }
    }
}

// swiftlint:enable function_body_length line_length
