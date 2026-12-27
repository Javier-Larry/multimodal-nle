import AppKit
import TimelineCore

/// Screen-space math for the timeline. Seconds stay `Double` here because this
/// is layout only; every value reaching L1 is converted by the model.
struct CanvasLayout {
    let bounds: CGRect
    let duration: Double
    var trackHeights: [CGFloat] = [76, 76]
    var pixelsPerSecond: Double = 18
    var scrollSeconds: Double = 0
    var frameDuration: Double = 1.0 / 30

    static let headerWidth: CGFloat = 178
    static let rightPadding: CGFloat = 12
    static let rulerHeight: CGFloat = 34
    static let rowGap: CGFloat = 6
    static let rowTop: CGFloat = 42

    var timelineMinX: CGFloat { Self.headerWidth }
    var timelineMaxX: CGFloat { bounds.maxX - Self.rightPadding }
    var visibleSeconds: Double {
        max(Double(timelineMaxX - timelineMinX) / max(pixelsPerSecond, 1), 0.1)
    }

    func seconds(of time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }

    func x(for seconds: Double) -> CGFloat {
        timelineMinX + CGFloat((seconds - scrollSeconds) * pixelsPerSecond)
    }

    func x(for time: RationalTime) -> CGFloat {
        x(for: seconds(of: time))
    }

    func seconds(atX position: CGFloat) -> Double {
        Double(position - timelineMinX) / max(pixelsPerSecond, 1) + scrollSeconds
    }

    /// Frame snap first, then nearby clip edges, the playhead, and zero.
    func snappedSeconds(
        atX position: CGFloat,
        edges: [Double] = [],
        playhead: Double? = nil,
        snap: Bool = true
    ) -> Double {
        let raw = seconds(atX: position)
        guard snap else { return max(raw, 0) }
        let frames = (raw / frameDuration).rounded() * frameDuration
        let tolerance = Double(7 / pixelsPerSecond)
        var candidates = edges
        if let playhead {
            candidates.append(playhead)
        }
        candidates.append(0)
        if let closest = candidates.min(by: {
            abs($0 - frames) < abs($1 - frames)
        }), abs(closest - frames) <= tolerance {
            return max(closest, 0)
        }
        return max(frames, 0)
    }

    func rowRect(_ index: Int) -> CGRect {
        guard trackHeights.indices.contains(index) else { return .null }
        var rowY = Self.rowTop
        for previous in 0..<index {
            rowY += trackHeights[previous] + Self.rowGap
        }
        return CGRect(
            x: Self.headerWidth,
            y: rowY,
            width: timelineMaxX - Self.headerWidth,
            height: trackHeights[index]
        )
    }

    var lastRowMaxY: CGFloat {
        rowRect(max(trackHeights.count - 1, 0)).maxY
    }

    /// Header controls share geometry with hit testing so drawing and clicks
    /// cannot drift apart.
    func headerButtons(index: Int) -> HeaderButtons {
        let row = rowRect(index)
        let size = CGSize(width: 18, height: 16)
        let top = row.minY + 8
        let startX = Self.headerWidth - 68
        return HeaderButtons(
            mute: CGRect(origin: CGPoint(x: startX, y: top), size: size),
            lock: CGRect(origin: CGPoint(x: startX + 22, y: top), size: size),
            hide: CGRect(origin: CGPoint(x: startX + 44, y: top), size: size)
        )
    }

    func shortTime(_ time: RationalTime) -> String {
        String(format: "%.1fs", seconds(of: time))
    }
}

struct HeaderButtons {
    let mute: CGRect
    let lock: CGRect
    let hide: CGRect
}

enum TimelineTimecode {
    static func string(seconds: Double, frameRate: Double) -> String {
        let clamped = max(seconds, 0)
        let totalSeconds = Int(clamped)
        let frames = Int(((clamped - Double(totalSeconds)) * frameRate).rounded())
        return String(
            format: "%02d:%02d:%02d:%02d",
            totalSeconds / 3600,
            (totalSeconds % 3600) / 60,
            totalSeconds % 60,
            frames
        )
    }
}

enum CanvasText {
    static func attributes(
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
            .foregroundColor: color
        ]
    }

    static func label(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: attributes(size: size, weight: weight, color: color)
        )
    }
}

enum Palette {
    static let background = InstrumentColor.hideDeep.nsColor
    static let panel = InstrumentColor.hideBase.nsColor
    static let rowBackground = InstrumentColor.hideBase.nsColor
    static let rowSelected = InstrumentColor.hideRaised.nsColor
    static let grid = InstrumentColor.bone.nsColor.withAlphaComponent(0.055)
    static let tick = InstrumentColor.linen.nsColor.withAlphaComponent(0.28)
    static let primaryText = InstrumentColor.bone.nsColor.withAlphaComponent(0.94)
    static let dimText = InstrumentColor.smoke.nsColor
    static let clipText = InstrumentColor.bone.nsColor.withAlphaComponent(0.94)
    static let clipBorder = InstrumentColor.recess.nsColor.withAlphaComponent(0.55)
    static let selection = InstrumentColor.mercury.nsColor
    static let editLine = InstrumentColor.cadmium.nsColor
    static let bubbleFill = InstrumentColor.hideRaised.nsColor.withAlphaComponent(0.96)
    static let waveform = InstrumentColor.phosphor.nsColor.withAlphaComponent(0.78)
    static let ghostFill = InstrumentColor.bone.nsColor.withAlphaComponent(0.12)
    static let ghostStroke = InstrumentColor.bone.nsColor.withAlphaComponent(0.55)
    static let headerBackground = InstrumentColor.hideDeep.nsColor
    static let sharedDrop = InstrumentColor.mercury.nsColor

    static func marker(_ color: MarkerColor) -> NSColor {
        switch color {
        case .blue: InstrumentColor.mercury.nsColor
        case .green: InstrumentColor.success.nsColor
        case .orange: InstrumentColor.cadmium.nsColor
        case .red: InstrumentColor.danger.nsColor
        case .purple: InstrumentColor.markerPurple.nsColor
        }
    }

    static let videoFill: (NSColor, NSColor) = (
        InstrumentColor.videoClipTop.nsColor,
        InstrumentColor.videoClipBottom.nsColor
    )
    static let audioFill: (NSColor, NSColor) = (
        InstrumentColor.audioClipTop.nsColor,
        InstrumentColor.audioClipBottom.nsColor
    )
}
