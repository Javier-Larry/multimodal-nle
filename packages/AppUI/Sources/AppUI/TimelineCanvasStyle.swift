import AppKit
import TimelineCore

/// Screen-space math for the timeline. Times stay `Double` here because this
/// is pure layout; every value that reaches L1 is converted by the model.
struct CanvasLayout {
    let bounds: CGRect
    let duration: Double

    static let headerWidth: CGFloat = 64
    static let rightPadding: CGFloat = 14
    static let rulerHeight: CGFloat = 30
    static let rowHeight: CGFloat = 72
    static let rowGap: CGFloat = 8
    static let rowTop: CGFloat = 36

    var timelineMinX: CGFloat { Self.headerWidth }
    var timelineMaxX: CGFloat { bounds.maxX - Self.rightPadding }

    func seconds(of time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }

    func x(for seconds: Double) -> CGFloat {
        guard duration > 0 else { return timelineMinX }
        let fraction = min(max(seconds / duration, 0), 1)
        return timelineMinX + CGFloat(fraction) * (timelineMaxX - timelineMinX)
    }

    func x(for time: RationalTime) -> CGFloat {
        x(for: seconds(of: time))
    }

    func seconds(atX position: CGFloat) -> Double {
        guard timelineMaxX > timelineMinX else { return 0 }
        let fraction = (position - timelineMinX) / (timelineMaxX - timelineMinX)
        return min(max(Double(fraction), 0), 1) * duration
    }

    func rowRect(_ index: Int) -> CGRect {
        CGRect(
            x: timelineMinX,
            y: Self.rowTop + CGFloat(index) * (Self.rowHeight + Self.rowGap),
            width: timelineMaxX - timelineMinX,
            height: Self.rowHeight
        )
    }

    func shortTime(_ time: RationalTime) -> String {
        String(format: "%.1fs", seconds(of: time))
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
}

enum Palette {
    static let background = NSColor(srgbRed: 0.067, green: 0.071, blue: 0.086, alpha: 1)
    static let panel = NSColor(srgbRed: 0.094, green: 0.102, blue: 0.122, alpha: 1)
    static let rowBackground = NSColor(srgbRed: 0.118, green: 0.125, blue: 0.149, alpha: 1)
    static let grid = NSColor.white.withAlphaComponent(0.045)
    static let tick = NSColor.white.withAlphaComponent(0.28)
    static let primaryText = NSColor.white.withAlphaComponent(0.92)
    static let dimText = NSColor.white.withAlphaComponent(0.45)
    static let clipText = NSColor.white.withAlphaComponent(0.85)
    static let clipBorder = NSColor.black.withAlphaComponent(0.35)
    static let selection = NSColor(srgbRed: 1.0, green: 0.78, blue: 0.25, alpha: 1)
    static let editLine = NSColor(srgbRed: 1.0, green: 0.58, blue: 0.16, alpha: 1)
    static let bubbleFill = NSColor(srgbRed: 0.157, green: 0.11, blue: 0.055, alpha: 0.96)
    static let waveform = NSColor.white.withAlphaComponent(0.28)

    static let videoFill: (NSColor, NSColor) = (
        NSColor(srgbRed: 0.36, green: 0.56, blue: 0.95, alpha: 1),
        NSColor(srgbRed: 0.19, green: 0.38, blue: 0.82, alpha: 1)
    )
    static let audioFill: (NSColor, NSColor) = (
        NSColor(srgbRed: 0.18, green: 0.72, blue: 0.54, alpha: 1),
        NSColor(srgbRed: 0.09, green: 0.55, blue: 0.41, alpha: 1)
    )
}
