import EditTools
import Foundation
import TimelineCore

public struct SpeedRampPiece: Hashable, Sendable {
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let speed: ClipSpeed

    public init(
        sourceRange: TimeRange,
        destRange: TimeRange,
        speed: ClipSpeed
    ) {
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.speed = speed
    }
}

/// Splits one constant-speed clip into a fixed number of adjacent pieces whose
/// speeds follow a linear ramp. The source window and destination window are
/// both preserved, so a ramp never shifts later clips.
public enum SpeedRampPlanner {
    public static func pieces(
        source: TimeRange,
        destination: TimeRange,
        startMultiplier: Double,
        endMultiplier: Double,
        steps: Int = 8
    ) -> [SpeedRampPiece] {
        let count = max(2, min(steps, 32))
        let start = clamp(startMultiplier, 0.1...8)
        let end = clamp(endMultiplier, 0.1...8)
        let multipliers = (0..<count).map { index in
            start + (end - start) * ((Double(index) + 0.5) / Double(count))
        }
        return pieces(
            source: source,
            destination: destination,
            multipliers: multipliers
        )
    }

    /// A free-form curve: each value is a speed multiplier sampled evenly
    /// across the destination window. Values are normalized to preserve the
    /// original source and destination windows.
    public static func pieces(
        source: TimeRange,
        destination: TimeRange,
        multipliers: [Double]
    ) -> [SpeedRampPiece] {
        let values = multipliers.map { clamp($0, 0.1...8) }
        let count = values.count
        guard count >= 2 else { return [] }
        let destSeconds = EditTime.seconds(destination.duration)
        let sourceSeconds = EditTime.seconds(source.duration)
        guard destSeconds > 0.05, sourceSeconds > 0.05 else { return [] }
        let base = sourceSeconds / destSeconds
        let weights = values
        let mean = weights.reduce(0, +) / Double(count)
        guard mean > 0.0001 else { return [] }
        let destStep = destSeconds / Double(count)
        let destStart = EditTime.seconds(destination.start)
        let sourceStart = EditTime.seconds(source.start)
        let sourceEnd = EditTime.seconds(source.end)
        var result: [SpeedRampPiece] = []
        var sourceCursor = sourceStart
        for index in 0..<count {
            let destPieceStart = destStart + Double(index) * destStep
            let destPieceEnd = destStart + Double(index + 1) * destStep
            let nextSource: Double
            if index == count - 1 {
                nextSource = sourceEnd
            } else {
                nextSource = sourceCursor
                    + destStep * base * weights[index] / mean
            }
            if let piece = makePiece(
                destStart: destPieceStart,
                destEnd: destPieceEnd,
                sourceStart: sourceCursor,
                sourceEnd: nextSource
            ) {
                result.append(piece)
            }
            sourceCursor = nextSource
        }
        return result
    }

    private static func makePiece(
        destStart: Double,
        destEnd: Double,
        sourceStart: Double,
        sourceEnd: Double
    ) -> SpeedRampPiece? {
        guard destEnd > destStart, sourceEnd > sourceStart,
              let destStartTime = EditTime.time(
                  seconds: destStart,
                  denominator: 1000
              ),
              let destEndTime = EditTime.time(
                  seconds: destEnd,
                  denominator: 1000
              ),
              let sourceStartTime = EditTime.time(
                  seconds: sourceStart,
                  denominator: 1000
              ),
              let sourceEndTime = EditTime.time(
                  seconds: sourceEnd,
                  denominator: 1000
              ),
              let destRange = try? TimeRange(
                  start: destStartTime,
                  end: destEndTime
              ),
              let sourceRange = try? TimeRange(
                  start: sourceStartTime,
                  end: sourceEndTime
              ),
              let speed = speed(
                  sourceDuration: sourceRange.duration,
                  destDuration: destRange.duration
              ) else {
            return nil
        }
        return SpeedRampPiece(
            sourceRange: sourceRange,
            destRange: destRange,
            speed: speed
        )
    }

    private static func speed(
        sourceDuration: RationalTime,
        destDuration: RationalTime
    ) -> ClipSpeed? {
        let num = sourceDuration.num.multipliedReportingOverflow(
            by: destDuration.den
        )
        let den = sourceDuration.den.multipliedReportingOverflow(
            by: destDuration.num
        )
        guard !num.overflow, !den.overflow,
              num.partialValue > 0, den.partialValue > 0 else {
            return nil
        }
        return try? ClipSpeed(
            num: num.partialValue,
            den: den.partialValue
        )
    }

    private static func clamp(
        _ value: Double,
        _ range: ClosedRange<Double>
    ) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
