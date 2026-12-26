// swiftlint:disable file_length type_body_length function_body_length cyclomatic_complexity large_tuple
@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import TimelineCore
@preconcurrency import Vision

/// What the tracker should follow on the first frame.
///
/// Coordinates are normalized to the frame with the origin at the top-left
/// corner, matching the render pipeline's transform space. Vision uses a
/// bottom-left origin, so conversion stays inside this file.
public enum TrackingTarget: Hashable, Sendable {
    /// Largest detected face on the first usable frame.
    case face
    /// A user-drawn rectangle in normalized top-left coordinates (0...1).
    case rect(CGRect)
    /// A point in normalized top-left coordinates; seeded as a small box.
    case point(CGPoint)
}

public enum MotionTrackingError: Error, Equatable, Sendable {
    case invalidRange
    case invalidTarget
    case noTargetFound
    case unreadableAsset
    case noFrames
}

/// One tracker result at a source timestamp. Lost samples carry the last
/// known geometry so consumers can decide whether to hold or stop.
public struct TrackingSample: Hashable, Sendable, Codable {
    public let time: Double
    public let centerX: Double
    public let centerY: Double
    public let width: Double
    public let height: Double
    public let confidence: Double
    public let isLost: Bool

    public init(
        time: Double,
        centerX: Double,
        centerY: Double,
        width: Double,
        height: Double,
        confidence: Double,
        isLost: Bool = false
    ) {
        self.time = time
        self.centerX = centerX
        self.centerY = centerY
        self.width = width
        self.height = height
        self.confidence = confidence
        self.isLost = isLost
    }
}

public struct TrackingPath: Hashable, Sendable, Codable {
    public let samples: [TrackingSample]

    public init(samples: [TrackingSample]) {
        self.samples = samples
    }

    public var validSamples: [TrackingSample] {
        samples.filter { !$0.isLost }
    }

    public var lostSampleCount: Int {
        samples.reduce(0) { $0 + ($1.isLost ? 1 : 0) }
    }
}

public struct MotionTrackingOptions: Hashable, Sendable {
    /// Seconds between analyzed source frames.
    public var sampleInterval: Double
    /// Hard cap on analyzed frames so long clips stay bounded. When the window
    /// would exceed the cap the interval is stretched uniformly.
    public var maxSamples: Int
    /// Frames are downscaled to this long edge before detection; normalized
    /// output coordinates are resolution independent.
    public var analysisLongEdge: CGFloat
    /// Tracker results below this confidence are marked lost.
    public var minimumConfidence: Float
    /// When face tracking fails, retry face detection near the last box.
    public var redetectFaces: Bool
    public var trackingLevel: VNRequestTrackingLevel

    public init(
        sampleInterval: Double = 1.0 / 24.0,
        maxSamples: Int = 600,
        analysisLongEdge: CGFloat = 640,
        minimumConfidence: Float = 0.3,
        redetectFaces: Bool = true,
        trackingLevel: VNRequestTrackingLevel = .fast
    ) {
        self.sampleInterval = sampleInterval
        self.maxSamples = maxSamples
        self.analysisLongEdge = analysisLongEdge
        self.minimumConfidence = minimumConfidence
        self.redetectFaces = redetectFaces
        self.trackingLevel = trackingLevel
    }
}

/// Offline object/face tracking over a clip's source window.
///
/// Results are plain samples; writing them into the timeline stays a separate
/// deterministic step (`TextTracker`, mask path builders). Nothing here runs
/// during playback or export, so the render path keeps no tracker state.
public enum MotionTracker {
    public static func track(
        assetURL: URL,
        sourceRange: TimeRange,
        target: TrackingTarget,
        options: MotionTrackingOptions = MotionTrackingOptions()
    ) async throws -> TrackingPath {
        let start = sourceRange.start.renderSeconds
        let end = sourceRange.end.renderSeconds
        try validate(start: start, end: end, target: target, options: options)
        return try await Task.detached(priority: .userInitiated) {
            try run(
                assetURL: assetURL,
                start: start,
                end: end,
                target: target,
                options: options
            )
        }.value
    }

    /// Synchronous entry point used by tests and headless callers.
    public static func trackSynchronously(
        assetURL: URL,
        sourceRange: TimeRange,
        target: TrackingTarget,
        options: MotionTrackingOptions = MotionTrackingOptions()
    ) throws -> TrackingPath {
        let start = sourceRange.start.renderSeconds
        let end = sourceRange.end.renderSeconds
        try validate(start: start, end: end, target: target, options: options)
        return try run(
            assetURL: assetURL,
            start: start,
            end: end,
            target: target,
            options: options
        )
    }

    /// Tracks several targets independently over the same source window.
    /// Targets are processed in order; a failure on any target fails the call.
    public static func track(
        assetURL: URL,
        sourceRange: TimeRange,
        targets: [TrackingTarget],
        options: MotionTrackingOptions = MotionTrackingOptions()
    ) async throws -> [TrackingPath] {
        guard !targets.isEmpty else {
            throw MotionTrackingError.invalidTarget
        }
        var paths: [TrackingPath] = []
        for target in targets {
            paths.append(
                try await track(
                    assetURL: assetURL,
                    sourceRange: sourceRange,
                    target: target,
                    options: options
                )
            )
        }
        return paths
    }

    private static func validate(
        start: Double,
        end: Double,
        target: TrackingTarget,
        options: MotionTrackingOptions
    ) throws {
        guard end > start,
              options.sampleInterval.isFinite, options.sampleInterval > 0,
              options.maxSamples > 0
        else {
            throw MotionTrackingError.invalidRange
        }
        if case let .rect(rect) = target {
            guard rect.width.isFinite, rect.height.isFinite,
                  rect.width >= 0.005, rect.height >= 0.005,
                  rect.midX.isFinite, rect.midY.isFinite
            else {
                throw MotionTrackingError.invalidTarget
            }
        }
        if case let .point(point) = target {
            guard point.x.isFinite, point.y.isFinite,
                  (0...1).contains(point.x), (0...1).contains(point.y)
            else {
                throw MotionTrackingError.invalidTarget
            }
        }
    }

    private static func run(
        assetURL: URL,
        start: Double,
        end: Double,
        target: TrackingTarget,
        options: MotionTrackingOptions
    ) throws -> TrackingPath {
        let asset = AVURLAsset(url: assetURL)
        guard !asset.tracks(withMediaType: .video).isEmpty else {
            throw MotionTrackingError.unreadableAsset
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(
            width: options.analysisLongEdge,
            height: options.analysisLongEdge
        )
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        let schedule = Self.schedule(
            start: start,
            end: end,
            interval: options.sampleInterval,
            cap: options.maxSamples
        )
        var samples: [TrackingSample] = []
        var tracker: ObjectTracker?
        var seeded = false
        var sawFrame = false
        var lastKnown: (x: Double, y: Double, w: Double, h: Double)?

        for seconds in schedule {
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let image = try? generator.copyCGImage(at: time, actualTime: nil) else {
                appendLost(time: seconds, lastKnown: lastKnown, to: &samples)
                continue
            }
            sawFrame = true

            var observation: VNDetectedObjectObservation?
            var measured = true

            if let active = tracker {
                if let result = active.step(image, options: options) {
                    observation = result
                } else {
                    tracker = nil
                }
            }

            if observation == nil, !seeded {
                let seed: VNDetectedObjectObservation?
                switch target {
                case .face:
                    seed = faceObservation(in: image, near: nil)
                case let .rect(rect):
                    seed = VNDetectedObjectObservation(
                        boundingBox: visionRect(fromTopLeft: rect)
                    )
                case let .point(point):
                    let rect = CGRect(
                        x: point.x - 0.05,
                        y: point.y - 0.05,
                        width: 0.1,
                        height: 0.1
                    ).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    seed = VNDetectedObjectObservation(
                        boundingBox: visionRect(fromTopLeft: rect)
                    )
                }
                if let seed {
                    seeded = true
                    observation = seed
                    measured = false
                    tracker = ObjectTracker(observation: seed, options: options)
                }
            } else if observation == nil, tracker == nil, options.redetectFaces,
                      case .face = target,
                      let redetected = faceObservation(in: image, near: lastKnown) {
                observation = redetected
                measured = false
                tracker = ObjectTracker(observation: redetected, options: options)
            }

            guard let observation else {
                appendLost(time: seconds, lastKnown: lastKnown, to: &samples)
                continue
            }
            let box = topLeftBox(fromVision: observation.boundingBox)
            let confidence = measured ? Double(observation.confidence) : 1
            if measured, observation.confidence < options.minimumConfidence {
                tracker = nil
                appendLost(time: seconds, lastKnown: lastKnown, to: &samples)
                continue
            }
            lastKnown = box
            samples.append(
                TrackingSample(
                    time: seconds,
                    centerX: box.x,
                    centerY: box.y,
                    width: box.w,
                    height: box.h,
                    confidence: confidence,
                    isLost: false
                )
            )
        }
        guard sawFrame else {
            throw MotionTrackingError.noFrames
        }
        guard samples.contains(where: { !$0.isLost }) else {
            throw MotionTrackingError.noTargetFound
        }
        return TrackingPath(samples: samples)
    }

    private static func appendLost(
        time: Double,
        lastKnown: (x: Double, y: Double, w: Double, h: Double)?,
        to samples: inout [TrackingSample]
    ) {
        guard let lastKnown else { return }
        samples.append(
            TrackingSample(
                time: time,
                centerX: lastKnown.x,
                centerY: lastKnown.y,
                width: lastKnown.w,
                height: lastKnown.h,
                confidence: 0,
                isLost: true
            )
        )
    }

    private static func topLeftBox(
        fromVision box: CGRect
    ) -> (x: Double, y: Double, w: Double, h: Double) {
        (
            x: Double(box.midX),
            y: Double(1 - box.midY),
            w: Double(box.width),
            h: Double(box.height)
        )
    }

    private static func visionRect(fromTopLeft rect: CGRect) -> CGRect {
        let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        let clamped = rect.intersection(bounds)
        let safe = clamped.isNull || clamped.width < 0.005 || clamped.height < 0.005
            ? rect
            : clamped
        return CGRect(
            x: safe.minX,
            y: 1 - safe.minY - safe.height,
            width: safe.width,
            height: safe.height
        )
    }

    private static func schedule(
        start: Double,
        end: Double,
        interval: Double,
        cap: Int
    ) -> [Double] {
        let span = end - start
        let raw = Int((span / interval).rounded(.up)) + 1
        let count = min(max(raw, 2), max(cap, 2))
        let step = raw > cap ? span / Double(count - 1) : interval
        return (0..<count).map { index in
            min(start + Double(index) * step, end)
        }
    }

    private static func faceObservation(
        in image: CGImage,
        near anchor: (x: Double, y: Double, w: Double, h: Double)?
    ) -> VNDetectedObjectObservation? {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        guard (try? handler.perform([request])) != nil,
              let faces = request.results, !faces.isEmpty
        else {
            return nil
        }
        if let anchor {
            let anchorPoint = CGPoint(x: anchor.x, y: anchor.y)
            let nearest = faces.min { lhs, rhs in
                let lhsPoint = CGPoint(x: lhs.boundingBox.midX, y: 1 - lhs.boundingBox.midY)
                let rhsPoint = CGPoint(x: rhs.boundingBox.midX, y: 1 - rhs.boundingBox.midY)
                return hypot(lhsPoint.x - anchorPoint.x, lhsPoint.y - anchorPoint.y)
                    < hypot(rhsPoint.x - anchorPoint.x, rhsPoint.y - anchorPoint.y)
            }
            if let nearest {
                return nearest
            }
        }
        return faces.max { lhs, rhs in
            lhs.boundingBox.width * lhs.boundingBox.height
                < rhs.boundingBox.width * rhs.boundingBox.height
        }
    }

    /// Stateful wrapper around Vision's sequence tracker.
    private final class ObjectTracker {
        let request: VNTrackObjectRequest
        let sequence = VNSequenceRequestHandler()
        private(set) var current: VNDetectedObjectObservation

        init(observation: VNDetectedObjectObservation, options: MotionTrackingOptions) {
            current = observation
            request = VNTrackObjectRequest(detectedObjectObservation: observation)
            request.trackingLevel = options.trackingLevel
        }

        func step(
            _ image: CGImage,
            options: MotionTrackingOptions
        ) -> VNDetectedObjectObservation? {
            request.inputObservation = current
            guard (try? sequence.perform([request], on: image, orientation: .up)) != nil,
                  let result = request.results?.first as? VNDetectedObjectObservation
            else {
                return nil
            }
            let box = result.boundingBox
            guard result.confidence >= options.minimumConfidence,
                  box.minX.isFinite, box.minY.isFinite,
                  box.width > 0, box.height > 0
            else {
                return nil
            }
            current = result
            return result
        }
    }
}

extension RationalTime {
    /// Render-side seconds conversion; L1 keeps its exact rational form.
    var renderSeconds: Double {
        Double(num) / Double(den)
    }
}

// swiftlint:enable file_length type_body_length function_body_length cyclomatic_complexity large_tuple
