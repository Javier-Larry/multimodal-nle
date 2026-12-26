import Foundation
import TimelineCore

/// Everything the structural evaluator needs besides the timeline itself.
public struct EditScoreContext: Hashable, Sendable {
    public let style: EditStyle
    public let pacing: EditPacing
    public let frameRate: RationalTime
    public let beats: BeatGrid?
    /// Render width / height. Text size is a fraction of the frame height, so
    /// whether a line fits depends on the aspect ratio.
    public let aspectRatio: Double
    /// Optional music structure analysis; enables section/phrase alignment and
    /// energy/density scoring without changing any legacy metric.
    public let musicStructure: MusicStructure?
    /// Optional structural blueprint; enables slot/anchor/variety findings.
    public let blueprint: EditBlueprint?

    public init(
        style: EditStyle,
        pacing: EditPacing,
        frameRate: RationalTime,
        beats: BeatGrid?,
        aspectRatio: Double = 16.0 / 9.0,
        musicStructure: MusicStructure? = nil,
        blueprint: EditBlueprint? = nil
    ) {
        self.style = style
        self.pacing = pacing
        self.frameRate = frameRate
        self.beats = beats
        self.aspectRatio = aspectRatio > 0 ? aspectRatio : 16.0 / 9.0
        self.musicStructure = musicStructure
        self.blueprint = blueprint
    }
}

/// Pure timeline scoring: no media decoding, no model inference.
///
/// Beat alignment measures how close cuts land to strong beats (with a
/// half-beat credit so musical off-beat cuts are not punished as misses).
/// Pacing fit compares the shot duration distribution against the distribution
/// the requested style and pacing expect. A uniform-duration bonus would make
/// every style converge on the same bland rhythm.
///
/// `findings` lists concrete layout problems a model or a person can act on:
/// jump cuts, flash frames, unreadable or colliding text, text outside the
/// title-safe area, and a late first change.
public enum StructuralEvaluator {
    /// Removing less than this much media time between two adjacent shots of
    /// the same asset reads as a jump cut rather than a deliberate new shot.
    public static let jumpCutWindowSeconds = 2.0
    /// Reading units per second a viewer can comfortably follow. One CJK
    /// character is one unit; a Latin letter is half a unit.
    public static let readingLimit = 9.0
    /// Title-safe area: the central (1 - 2 × inset) of the frame.
    public static let safeInset = 0.05

    // swiftlint:disable:next function_body_length
    public static func evaluate(
        sequence: Sequence,
        context: EditScoreContext
    ) -> EditScore {
        let primary = primaryVideoTrack(in: sequence)
        let shots = sortedShots(in: primary)
        let durations = shots.map(\.destRange.duration)
        let seconds = durations.map(EditTime.seconds)
        let layout = findings(
            sequence: sequence,
            aspectRatio: context.aspectRatio,
            frameRate: context.frameRate,
            blueprint: context.blueprint
        )

        let issues = technicalIssues(primary: primary, shots: shots, sequence: sequence)

        let alignment = beatAlignment(
            cuts: cutTimes(in: shots),
            beats: context.beats,
            frameRate: context.frameRate
        )
        let variation = coefficientOfVariation(seconds)
        let mean = seconds.isEmpty
            ? nil
            : seconds.reduce(0, +) / Double(seconds.count)
        let pacingFit = pacingFit(
            meanSeconds: mean,
            variation: variation,
            style: context.style,
            pacing: context.pacing
        )
        let transitionCount = shots.filter { $0.transitionOut != nil }.count
        let transitionDensity = shots.count > 1
            ? Double(transitionCount) / Double(shots.count - 1)
            : 0
        let blueprintResult = context.blueprint.map { blueprint in
            blueprintConformance(
                blueprint: blueprint,
                shots: shots.map { clip in
                    BlueprintShot(
                        role: nil,
                        clipID: clip.id,
                        assetID: clip.assetID,
                        startSeconds: EditTime.seconds(clip.destRange.start),
                        durationSeconds: EditTime.seconds(clip.destRange.duration)
                    )
                },
                totalDurationSeconds: EditTime.seconds(sequence.duration)
            )
        }
        let music = context.musicStructure.map {
            musicMetrics(shots: shots, structure: $0)
        }

        return EditScore(
            technicalPass: issues.isEmpty,
            technicalIssues: issues,
            beatAlignment: alignment,
            pacingFit: pacingFit,
            durationVariation: variation,
            transitionDensity: transitionDensity,
            shotCount: shots.count,
            shotDurations: durations,
            meanShotDuration: mean.flatMap { EditTime.time(seconds: $0, denominator: 1000) },
            jumpCuts: layout.filter { $0.code == .jumpCut }.count,
            textIssues: layout
                .filter { $0.code.isTextLayout }
                .map(\.message),
            hookSeconds: hookSeconds(sequence: sequence, primary: shots),
            musicSectionAlignment: music?.sectionAlignment,
            energyDensityFit: music?.energyDensityFit,
            blueprintFit: blueprintResult?.fit
        )
    }

    /// Problems that make a cut undeliverable regardless of taste. Kept apart
    /// from `evaluate` so the scoring body reads as the formula it is.
    private static func technicalIssues(
        primary: Track?,
        shots: [Clip],
        sequence: Sequence
    ) -> [String] {
        var issues: [String] = []
        if primary == nil {
            issues.append("no video track")
        }
        if shots.isEmpty {
            issues.append("no video shots")
        }
        if sequence.duration <= .zero {
            issues.append("sequence has no duration")
        }
        for shot in shots where shot.destRange.duration <= .zero {
            issues.append("zero-length shot \(shot.id)")
        }
        return issues
    }

    public static func evaluate(
        project: Project,
        sequenceID: SequenceID,
        context: EditScoreContext
    ) -> EditScore? {
        project.sequences
            .first { $0.id == sequenceID }
            .map { evaluate(sequence: $0, context: context) }
    }

    /// The montage track is the video track with the most clips; ties keep the
    /// earlier (visually higher) track.
    public static func primaryVideoTrack(in sequence: Sequence) -> Track? {
        var selected: Track?
        for track in sequence.tracks where track.kind == .video {
            if let current = selected, current.clips.count >= track.clips.count {
                continue
            }
            selected = track
        }
        return selected
    }

    static func sortedShots(in track: Track?) -> [Clip] {
        guard let track else { return [] }
        return track.clips.sorted { $0.destRange.start < $1.destRange.start }
    }

    private static func cutTimes(in shots: [Clip]) -> [Double] {
        guard shots.count > 1 else { return [] }
        return shots.dropFirst().map { EditTime.seconds($0.destRange.start) }
    }

    public static func beatAlignment(
        cuts: [Double],
        beats: BeatGrid?,
        frameRate: RationalTime
    ) -> Double? {
        guard let beats, beats.beats.count >= 2, !cuts.isEmpty else { return nil }
        let tolerance = cutToleranceSeconds(frameRate: frameRate)
        guard tolerance > 0 else { return nil }

        let grid = beats.beats.map {
            (time: EditTime.seconds($0.time), strength: $0.strength)
        }
        var weighted = 0.0
        var weights = 0.0
        for cut in cuts {
            let match = matchQuality(cut: cut, grid: grid, tolerance: tolerance)
            // Beat strength is a weight, not a ceiling: a cut that lands
            // exactly on a medium beat still counts as aligned, while missing
            // a strong beat costs more than missing a weak one.
            weighted += match.quality * match.weight
            weights += match.weight
        }
        guard weights > 0 else { return 0 }
        return clamp01(weighted / weights)
    }

    /// Half a frame, capped at 60 ms: a cut must be visually on the beat, not
    /// merely within a loose fraction of a second.
    public static func cutToleranceSeconds(frameRate: RationalTime) -> Double {
        let frameSeconds = Double(frameRate.den) / Double(frameRate.num)
        guard frameSeconds.isFinite, frameSeconds > 0 else { return 0 }
        return min(frameSeconds * 0.5, 0.06)
    }

    private static func matchQuality(
        cut: Double,
        grid: [(time: Double, strength: Double)],
        tolerance: Double
    ) -> (quality: Double, weight: Double) {
        var best = (quality: 0.0, weight: 0.0)
        for beat in grid {
            let distance = abs(cut - beat.time)
            guard distance <= tolerance else { continue }
            let quality = 1 - distance / tolerance
            if quality > best.quality {
                best = (quality, beat.strength)
            }
        }
        for index in 0..<(grid.count - 1) {
            let left = grid[index]
            let right = grid[index + 1]
            let midpoint = (left.time + right.time) / 2
            let distance = abs(cut - midpoint)
            guard distance <= tolerance else { continue }
            let strength = (left.strength + right.strength) / 2
            let quality = 0.6 * (1 - distance / tolerance)
            if quality > best.quality {
                best = (quality, strength)
            }
        }
        return best
    }

    private static func coefficientOfVariation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        guard mean > 0 else { return 0 }
        let variance = values.reduce(0) { partial, value in
            partial + (value - mean) * (value - mean)
        } / Double(values.count)
        return variance.squareRoot() / mean
    }

    /// Expected shot-duration distribution per style and pacing.
    public static func durationTargets(
        style: EditStyle,
        pacing: EditPacing
    ) -> (meanSeconds: Double, variation: Double) {
        let baseMean: Double
        let variation: Double
        switch pacing {
        case .fastCut:
            baseMean = 0.9
            variation = 0.25
        case .moderate:
            baseMean = 2.0
            variation = 0.3
        case .slowBurn:
            baseMean = 4.0
            variation = 0.4
        }
        let styleFactor: Double
        switch style {
        case .energetic:
            styleFactor = 0.85
        case .vlog:
            styleFactor = 1.0
        case .cinematic:
            styleFactor = 1.25
        case .documentary:
            styleFactor = 1.35
        }
        return (baseMean * styleFactor, variation)
    }

    private static func pacingFit(
        meanSeconds: Double?,
        variation: Double,
        style: EditStyle,
        pacing: EditPacing
    ) -> Double {
        guard let meanSeconds, meanSeconds > 0 else { return 0 }
        let targets = durationTargets(style: style, pacing: pacing)
        let meanFit = gaussian(
            value: log(meanSeconds),
            center: log(targets.meanSeconds),
            sigma: 0.45
        )
        let variationFit = gaussian(
            value: variation,
            center: targets.variation,
            sigma: 0.45
        )
        return clamp01((meanFit * variationFit).squareRoot())
    }

    private static func gaussian(
        value: Double,
        center: Double,
        sigma: Double
    ) -> Double {
        let delta = (value - center) / sigma
        return exp(-0.5 * delta * delta)
    }

    private static func clamp01(_ value: Double) -> Double {
        min(1, max(0, value))
    }
}
