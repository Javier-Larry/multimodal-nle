import CoreGraphics
import Foundation
import TimelineCore

/// Rasterizes editable text into a full-frame transparent CGImage. Transform
/// keyframes then move/scale/rotate it like any other layer.
enum TextRasterizer {
    static func image(text: ClipText, size: CGSize) -> CGImage? {
        RichTextRenderer.image(
            text: text.content,
            style: RichTextStyle(text),
            size: size
        )
    }

    static func image(text: String, style: RichTextStyle, size: CGSize) -> CGImage? {
        RichTextRenderer.image(text: text, style: style, size: size)
    }
}
