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
    static let background = NSColor(srgbRed: 0.075, green: 0.082, blue: 0.102, alpha: 1)
    static let panel = NSColor(srgbRed: 0.102, green: 0.11, blue: 0.129, alpha: 1)
    static let rowBackground = NSColor(srgbRed: 0.129, green: 0.141, blue: 0.165, alpha: 1)
    static let rowSelected = NSColor(srgbRed: 0.153, green: 0.169, blue: 0.2, alpha: 1)
    static let grid = NSColor.white.withAlphaComponent(0.045)
    static let tick = NSColor.white.withAlphaComponent(0.24)
    static let primaryText = NSColor.white.withAlphaComponent(0.92)
    static let dimText = NSColor.white.withAlphaComponent(0.45)
    static let clipText = NSColor.white.withAlphaComponent(0.9)
    static let clipBorder = NSColor.black.withAlphaComponent(0.4)
    static let selection = NSColor(srgbRed: 0.32, green: 0.62, blue: 1.0, alpha: 1)
    static let editLine = NSColor(srgbRed: 1.0, green: 0.36, blue: 0.2, alpha: 1)
    static let bubbleFill = NSColor(srgbRed: 0.157, green: 0.11, blue: 0.055, alpha: 0.96)
    static let waveform = NSColor(srgbRed: 0.72, green: 1.0, blue: 0.86, alpha: 0.75)
    static let ghostFill = NSColor.white.withAlphaComponent(0.12)
    static let ghostStroke = NSColor.white.withAlphaComponent(0.55)
    static let headerBackground = NSColor(srgbRed: 0.11, green: 0.118, blue: 0.141, alpha: 1)
    static let sharedDrop = NSColor(srgbRed: 0.32, green: 0.62, blue: 1.0, alpha: 1)

    static func marker(_ color: MarkerColor) -> NSColor {
        switch color {
        case .blue: NSColor(srgbRed: 0.30, green: 0.60, blue: 1.00, alpha: 1)
        case .green: NSColor(srgbRed: 0.20, green: 0.83, blue: 0.60, alpha: 1)
        case .orange: NSColor(srgbRed: 1.00, green: 0.62, blue: 0.26, alpha: 1)
        case .red: NSColor(srgbRed: 1.00, green: 0.42, blue: 0.42, alpha: 1)
        case .purple: NSColor(srgbRed: 0.70, green: 0.53, blue: 1.00, alpha: 1)
        }
    }

    static let videoFill: (NSColor, NSColor) = (
        NSColor(srgbRed: 0.27, green: 0.48, blue: 0.86, alpha: 1),
        NSColor(srgbRed: 0.16, green: 0.3, blue: 0.62, alpha: 1)
    )
    static let audioFill: (NSColor, NSColor) = (
        NSColor(srgbRed: 0.16, green: 0.55, blue: 0.42, alpha: 1),
        NSColor(srgbRed: 0.09, green: 0.39, blue: 0.31, alpha: 1)
    )
}
