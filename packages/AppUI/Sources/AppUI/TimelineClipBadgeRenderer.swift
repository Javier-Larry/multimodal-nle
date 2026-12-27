import AppKit
import TimelineCore

/// Small corner badges for speed, grade, LUT, key, masks, animation, and
/// transitions. Kept separate so the clip renderer stays about pixels.
@MainActor
struct TimelineClipBadgeRenderer {
    func draw(clip: Clip, rect: CGRect) {
        let badges = sourceBadges(clip) + lookBadges(clip)
        guard !badges.isEmpty, rect.width > 40 else { return }

        var badgeX = rect.maxX - 4
        for badge in badges.reversed() {
            let label = CanvasText.label(
                badge,
                size: 8,
                weight: .bold,
                color: InstrumentColor.recess.nsColor
            )
            let size = label.size()
            let badgeRect = CGRect(
                x: badgeX - size.width - 8,
                y: rect.minY + 4,
                width: size.width + 8,
                height: size.height + 3
            )
            Palette.selection.withAlphaComponent(0.9).setFill()
            NSBezierPath(
                roundedRect: badgeRect,
                xRadius: 3,
                yRadius: 3
            ).fill()
            label.draw(at: CGPoint(x: badgeRect.minX + 4, y: badgeRect.minY + 1))
            badgeX = badgeRect.minX - 3
            if badgeX < rect.minX + 30 {
                break
            }
        }
    }

    private func sourceBadges(_ clip: Clip) -> [String] {
        switch clip.sourceKind {
        case .text:
            ["文"]
        case .image:
            ["图"]
        case .sequence:
            ["序"]
        case .video:
            []
        }
    }

    private func lookBadges(_ clip: Clip) -> [String] {
        var badges: [String] = []
        if !clip.speed.isNormal {
            badges.append(speedText(clip.speed))
        }
        if clip.color != .identity {
            badges.append("色")
        }
        if clip.lut != nil {
            badges.append("LUT")
        }
        if clip.chromaKey != nil {
            badges.append("键")
        }
        if !clip.masks.isEmpty {
            badges.append("遮")
        }
        if clip.animation != nil {
            badges.append("动")
        }
        if clip.transitionOut != nil {
            badges.append("转")
        }
        return badges
    }

    private func speedText(_ speed: ClipSpeed) -> String {
        if speed.den == 1 {
            return "\(speed.num)×"
        }
        let value = Double(speed.num) / Double(speed.den)
        return String(format: "%.2g×", value)
    }
}
