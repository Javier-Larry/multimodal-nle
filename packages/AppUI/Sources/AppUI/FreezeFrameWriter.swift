import CoreImage
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum FreezeFrameError: Error {
    case imageCreationFailed
    case destinationFailed
}

public enum FreezeFrameWriter {
    /// Writes a rendered BGRA frame as a lossless PNG. The frame is at export
    /// resolution, so a freeze keeps the same detail as the surrounding clip.
    public static func writePNG(
        _ buffer: CVPixelBuffer,
        to url: URL
    ) throws {
        let image = CIImage(cvPixelBuffer: buffer)
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(image, from: image.extent) else {
            throw FreezeFrameError.imageCreationFailed
        }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw FreezeFrameError.destinationFailed
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw FreezeFrameError.destinationFailed
        }
    }
}
