import CoreVideo
import Foundation

public enum FrameColorStats {
    /// Averages BGRA bytes, skipping fully transparent pixels. The frame is
    /// small (typically 160×90) so this stays cheap enough for a button press.
    public static func average(
        of buffer: CVPixelBuffer
    ) -> ShotColorStats? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else {
            return nil
        }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var count = 0.0
        for row in 0..<height {
            let line = pixels + row * bytesPerRow
            for column in 0..<width {
                let pixel = line + column * 4
                if pixel[3] == 0 {
                    continue
                }
                blue += Double(pixel[0])
                green += Double(pixel[1])
                red += Double(pixel[2])
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return ShotColorStats(
            red: red / count / 255,
            green: green / count / 255,
            blue: blue / count / 255
        )
    }
}
