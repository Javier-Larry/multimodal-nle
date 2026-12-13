import CoreImage
import EditTools
import Foundation
import ImageIO
import RenderPipeline
import TimelineCore
import UniformTypeIdentifiers

/// A still sampled from the cut for visual review. Only the path crosses IPC;
/// frame bytes never travel over the socket.
public struct DraftFrame: Codable, Hashable, Sendable {
    public let path: String
    public let label: String
    public let timeSeconds: Double

    public init(path: String, label: String, timeSeconds: Double) {
        self.path = path
        self.label = label
        self.timeSeconds = timeSeconds
    }
}

/// Deterministic findings plus an optional vision critique of sampled frames.
/// The deterministic half always runs; the vision half is opt-in because it
/// costs tokens and needs a key.
public struct DraftReviewReport: Sendable {
    public let findings: [EditFinding]
    public let score: EditScore
    public let frames: [DraftFrame]
    public let critique: AgentCritique?

    public init(
        findings: [EditFinding],
        score: EditScore,
        frames: [DraftFrame],
        critique: AgentCritique?
    ) {
        self.findings = findings
        self.score = score
        self.frames = frames
        self.critique = critique
    }

    /// A cut needs another pass when the engine finds a real problem or the
    /// vision reviewer says revise. Warnings alone do not block approval.
    public var needsRevision: Bool {
        findings.contains { $0.severity == .error }
            || critique?.verdict == .revise
    }

    public var summary: String {
        var parts: [String] = []
        if findings.isEmpty {
            parts.append("结构检查通过")
        } else {
            parts.append("结构问题 \(findings.count) 个")
        }
        if let critique {
            parts.append("视觉评分 \(critique.score)")
        }
        return parts.joined(separator: " · ")
    }

    /// Text fed back to the model or shown in the review card.
    public func promptText() -> String {
        var lines: [String] = []
        if findings.isEmpty {
            lines.append("Deterministic review: no structural findings.")
        } else {
            lines.append("Deterministic review findings:")
            for finding in findings {
                let time = finding.timeSeconds.map {
                    String(format: " at %.2fs", $0)
                } ?? ""
                lines.append(
                    "- [\(finding.severity.rawValue)] \(finding.code.rawValue)\(time): "
                        + finding.message
                )
            }
        }
        if let critique {
            lines.append(
                "Vision review (\(critique.verdict.rawValue), \(critique.score)/100):"
            )
            lines.append(contentsOf: critique.issues.map { "- \($0)" })
            if !critique.suggestions.isEmpty {
                lines.append("Suggested fixes:")
                lines.append(contentsOf: critique.suggestions.map { "- \($0)" })
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// Transport seam for the vision reviewer, so tests do not need a socket.
public protocol DraftCritiqueService: AnyObject {
    func critique(
        rubric: String,
        frames: [(path: String, label: String?)]
    ) throws -> AgentCritique
}

public final class CloudDraftCritiqueService: DraftCritiqueService {
    private let client: AgentClient
    private let provider: LLMProviderSettings
    private let apiKey: String

    public init(
        client: AgentClient,
        provider: LLMProviderSettings,
        apiKey: String
    ) {
        self.client = client
        self.provider = provider
        self.apiKey = apiKey
    }

    public func critique(
        rubric: String,
        frames: [(path: String, label: String?)]
    ) throws -> AgentCritique {
        try client.critique(
            rubric: rubric,
            frames: frames,
            provider: provider,
            apiKey: apiKey
        )
    }
}

/// Inputs for sampling one cut. Kept in a struct so the public API stays
/// stable as review options grow.
public struct DraftFrameRequest: Sendable {
    public var project: Project
    public var sequenceID: SequenceID
    public var assets: [AssetID: URL]
    public var settings: RenderSettings
    public var maximumFrames: Int
    public var directory: URL

    public init(
        project: Project,
        sequenceID: SequenceID,
        assets: [AssetID: URL],
        settings: RenderSettings,
        maximumFrames: Int,
        directory: URL
    ) {
        self.project = project
        self.sequenceID = sequenceID
        self.assets = assets
        self.settings = settings
        self.maximumFrames = maximumFrames
        self.directory = directory
    }
}

/// Full review inputs: frame sampling plus deterministic scoring. The critique
/// service is optional; without it only the deterministic half runs.
public struct DraftReviewRequest {
    public var project: Project
    public var sequenceID: SequenceID
    public var assets: [AssetID: URL]
    public var settings: RenderSettings
    public var frameRate: RationalTime
    public var aspectRatio: Double
    public var style: EditStyle
    public var pacing: EditPacing
    public var maximumFrames: Int
    public var directory: URL
    public var critiqueService: (any DraftCritiqueService)?

    public init(
        project: Project,
        sequenceID: SequenceID,
        assets: [AssetID: URL],
        settings: RenderSettings,
        frameRate: RationalTime,
        aspectRatio: Double,
        style: EditStyle = .vlog,
        pacing: EditPacing = .moderate,
        maximumFrames: Int,
        directory: URL,
        critiqueService: (any DraftCritiqueService)? = nil
    ) {
        self.project = project
        self.sequenceID = sequenceID
        self.assets = assets
        self.settings = settings
        self.frameRate = frameRate
        self.aspectRatio = aspectRatio
        self.style = style
        self.pacing = pacing
        self.maximumFrames = maximumFrames
        self.directory = directory
        self.critiqueService = critiqueService
    }
}

public enum DraftReviewPipeline {
    /// Samples at shot midpoints so no frame straddles a cut. Long cuts are
    /// represented by their middle; the opening also gets an early frame.
    public static func frameTimes(
        sequence: Sequence,
        maximumFrames: Int
    ) -> [RationalTime] {
        guard maximumFrames > 0 else { return [] }
        let shots = sequence.tracks
            .filter { $0.kind == .video && !$0.isHidden }
            .flatMap(\.clips)
            .filter { $0.sourceKind != .text }
            .sorted { $0.destRange.start < $1.destRange.start }
        var times: [RationalTime] = []
        if let first = shots.first, first.destRange.duration > .zero {
            times.append(first.destRange.start)
        }
        for shot in shots where times.count < maximumFrames {
            guard shot.destRange.duration > .zero else { continue }
            guard let half = try? RationalTime(
                num: shot.destRange.duration.num,
                den: shot.destRange.duration.den * 2
            ), let middle = try? shot.destRange.start + half,
            middle < shot.destRange.end else {
                continue
            }
            times.append(middle)
        }
        var seen = Set<RationalTime>()
        return times.filter { seen.insert($0).inserted }.prefix(maximumFrames).map { $0 }
    }

    @MainActor
    public static func sampleFrames(_ request: DraftFrameRequest) async throws -> [DraftFrame] {
        guard let sequence = request.project.sequences.first(
            where: { $0.id == request.sequenceID }
        ) else {
            return []
        }
        let times = frameTimes(
            sequence: sequence,
            maximumFrames: request.maximumFrames
        )
        guard !times.isEmpty else { return [] }
        let plan = try CompositionPlan.make(
            sequence: sequence,
            in: request.project
        )
        try FileManager.default.createDirectory(
            at: request.directory,
            withIntermediateDirectories: true
        )
        let sampler = FrameSampler()
        var frames: [DraftFrame] = []
        for (index, time) in times.enumerated() {
            do {
                let buffer = try await sampler.bgraFrame(
                    plan: plan,
                    assets: request.assets,
                    settings: request.settings,
                    at: time
                )
                let url = request.directory.appendingPathComponent("draft-\(index).jpg")
                try writeJPEG(buffer, to: url)
                frames.append(
                    DraftFrame(
                        path: url.path,
                        label: String(
                            format: "frame %d at %.2fs",
                            index + 1,
                            seconds(time)
                        ),
                        timeSeconds: seconds(time)
                    )
                )
            } catch {
                // One unreadable frame should not sink the whole review.
                continue
            }
        }
        return frames
    }

    @MainActor
    public static func review(_ request: DraftReviewRequest) async throws -> DraftReviewReport {
        guard let sequence = request.project.sequences.first(
            where: { $0.id == request.sequenceID }
        ) else {
            throw ToolError(.invalidArgument, "Sequence \(request.sequenceID) does not exist.")
        }
        let findings = StructuralEvaluator.findings(
            sequence: sequence,
            aspectRatio: request.aspectRatio,
            frameRate: request.frameRate
        )
        let score = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: EditScoreContext(
                style: request.style,
                pacing: request.pacing,
                frameRate: request.frameRate,
                beats: nil,
                aspectRatio: request.aspectRatio
            )
        )
        var frames: [DraftFrame] = []
        var critique: AgentCritique?
        if let critiqueService = request.critiqueService, request.maximumFrames > 0 {
            frames = try await sampleFrames(
                DraftFrameRequest(
                    project: request.project,
                    sequenceID: request.sequenceID,
                    assets: request.assets,
                    settings: request.settings,
                    maximumFrames: request.maximumFrames,
                    directory: request.directory
                )
            )
            if !frames.isEmpty {
                critique = try critiqueService.critique(
                    rubric: rubric(
                        aspectRatio: request.aspectRatio,
                        frameRate: request.frameRate
                    ),
                    frames: frames.map { (path: $0.path, label: $0.label) }
                )
            }
        }
        return DraftReviewReport(
            findings: findings,
            score: score,
            frames: frames,
            critique: critique
        )
    }

    public static func rubric(
        aspectRatio: Double,
        frameRate: RationalTime
    ) -> String {
        let shape = aspectRatio > 1.2 ? "horizontal" : "vertical"
        let fps = String(format: "%.2f", Double(frameRate.num) / Double(frameRate.den))
        return """
        Review this \(shape) social video at \(fps) fps. Check composition,
        exposure, text legibility, continuity between adjacent frames, and
        whether the opening frame earns attention. Flag anything a viewer
        would notice without looking for it.
        """
    }

    // MARK: - JPEG

    @MainActor
    private static func writeJPEG(_ buffer: CVPixelBuffer, to url: URL) throws {
        let image = CIImage(cvPixelBuffer: buffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(image, from: image.extent) else {
            throw ToolError(.internalError, "Cannot convert the draft frame to an image.")
        }
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ToolError(.internalError, "Cannot create \(url.lastPathComponent).")
        }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
        CGImageDestinationAddImage(destination, cgImage, options)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError(.internalError, "Cannot write \(url.lastPathComponent).")
        }
    }

    private static func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }
}
