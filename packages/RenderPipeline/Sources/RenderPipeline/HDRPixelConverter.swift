import CoreVideo
import Foundation

/// Color math shared by the HDR encoder and tests.
///
/// The 8-bit BGRA frames from the Metal compositor are interpreted as sRGB
/// (Rec.709 primaries), converted to linear light, mapped into BT.2020, and
/// encoded with the selected HDR transfer function. Reference white (sRGB 1.0)
/// is mapped to 75% HLG signal or 100 nits PQ, so SDR timeline content lands
/// at a normal diffuse-white brightness inside the HDR container.
enum HDRColorScience {
    static let hlgA = 0.17883277
    static let hlgB = 0.28466892
    static let hlgC = 0.55991073
    static let hlgReferenceWhiteSignal = 0.75
    static let pqM1 = 0.1593017578125
    static let pqM2 = 78.84375
    static let pqC1 = 0.8359375
    static let pqC2 = 18.8515625
    static let pqC3 = 18.6875
    static let pqReferenceWhiteNits = 100.0
    static let pqPeakNits = 10_000.0
    static let bt2020LumaRed = 0.2627
    static let bt2020LumaGreen = 0.6780
    static let bt2020LumaBlue = 0.0593
    static let videoRangeLumaBlack = 64.0
    static let videoRangeLumaScale = 876.0
    static let videoRangeChromaZero = 512.0
    static let videoRangeChromaScale = 896.0

    /// Linear sRGB to linear BT.2020 matrix (BT.2087), row-major.
    static let srgbToBT2020: ( // swiftlint:disable:this large_tuple
        // swiftlint:disable:next large_tuple
        red: (Double, Double, Double),
        // swiftlint:disable:next large_tuple
        green: (Double, Double, Double),
        // swiftlint:disable:next large_tuple
        blue: (Double, Double, Double)
    ) = (
        (0.6274039, 0.3292830, 0.0433131),
        (0.0690973, 0.9195404, 0.0113623),
        (0.0163914, 0.0880133, 0.8955953)
    )

    static func srgbToLinear(_ encoded: Double) -> Double {
        if encoded <= 0.04045 {
            return encoded / 12.92
        }
        return pow((encoded + 0.055) / 1.055, 2.4)
    }

    /// HLG opto-electronic transfer function for scene-linear light in 0...1.
    static func hlgOETF(sceneLinear: Double) -> Double {
        let clamped = min(max(sceneLinear, 0), 1)
        if clamped <= 1.0 / 12.0 {
            return sqrt(3 * clamped)
        }
        return hlgA * log(12 * clamped - hlgB) + hlgC
    }

    /// PQ opto-electronic transfer function for absolute luminance in nits.
    static func pqOETF(luminanceNits: Double) -> Double {
        let normalized = min(max(luminanceNits / pqPeakNits, 0), 1)
        let yPower = pow(normalized, pqM1)
        return pow((pqC1 + pqC2 * yPower) / (1 + pqC3 * yPower), pqM2)
    }

    /// Scene-linear light that encodes to 75% HLG signal (diffuse white).
    static let hlgReferenceWhiteSceneLinear = (exp((hlgReferenceWhiteSignal - hlgC) / hlgA) + hlgB) / 12

    /// HLG signal for a reference-linear value where 1.0 is diffuse white.
    static func hlgSignal(forReferenceLinear value: Double) -> Double {
        hlgOETF(sceneLinear: max(value, 0) * hlgReferenceWhiteSceneLinear)
    }

    /// PQ signal for a reference-linear value where 1.0 is 100 nits.
    static func pqSignal(forReferenceLinear value: Double) -> Double {
        pqOETF(luminanceNits: max(value, 0) * pqReferenceWhiteNits)
    }
}

/// Converts BGRA8 working frames into 10-bit video-range BT.2020 Y'CbCr using
/// the selected HDR transfer function.
///
/// Lookup tables are built once per export so per-pixel cost is a handful of
/// multiplies and table reads instead of `pow`/`log` calls.
struct HDRPixelConverter: Sendable {
    let transferFunction: HDRTransferFunction
    let width: Int
    let height: Int
    private let linearLUT: [Float]
    private let signalLUT: [Float]

    init(transferFunction: HDRTransferFunction, width: Int, height: Int) {
        self.transferFunction = transferFunction
        self.width = width
        self.height = height
        self.linearLUT = (0..<256).map { value in
            Float(HDRColorScience.srgbToLinear(Double(value) / 255))
        }
        let encode: (Double) -> Double
        switch transferFunction {
        case .hlg:
            encode = HDRColorScience.hlgSignal(forReferenceLinear:)
        case .pq:
            encode = HDRColorScience.pqSignal(forReferenceLinear:)
        }
        self.signalLUT = (0..<65536).map { index in
            Float(encode(Double(index) / 65535))
        }
    }

    /// Converts one BGRA8 frame into a 10-bit 4:2:0 video-range pixel buffer.
    ///
    /// `destination` must be `kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange`
    /// with the same dimensions as the converter and the source frame.
    func convert(source: CVPixelBuffer, into destination: CVPixelBuffer) throws { // swiftlint:disable:this function_body_length
        guard CVPixelBufferGetPixelFormatType(source) == kCVPixelFormatType_32BGRA,
              CVPixelBufferGetWidth(source) == width,
              CVPixelBufferGetHeight(source) == height,
              CVPixelBufferGetPixelFormatType(destination) == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
              CVPixelBufferGetWidth(destination) == width,
              CVPixelBufferGetHeight(destination) == height,
              CVPixelBufferGetPlaneCount(destination) == 2 else {
            throw HDRExportError.pixelBufferUnavailable
        }
        CVPixelBufferLockBaseAddress(source, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        CVPixelBufferLockBaseAddress(destination, [])
        defer { CVPixelBufferUnlockBaseAddress(destination, []) }
        guard let sourceRaw = CVPixelBufferGetBaseAddress(source),
              let lumaRaw = CVPixelBufferGetBaseAddressOfPlane(destination, 0),
              let chromaRaw = CVPixelBufferGetBaseAddressOfPlane(destination, 1) else {
            throw HDRExportError.pixelBufferUnavailable
        }
        let sourceBase = sourceRaw.assumingMemoryBound(to: UInt8.self)
        let lumaBase = lumaRaw.assumingMemoryBound(to: UInt16.self)
        let chromaBase = chromaRaw.assumingMemoryBound(to: UInt16.self)
        let sourceStride = CVPixelBufferGetBytesPerRow(source)
        let lumaStride = CVPixelBufferGetBytesPerRowOfPlane(destination, 0) / MemoryLayout<UInt16>.size
        let chromaStride = CVPixelBufferGetBytesPerRowOfPlane(destination, 1) / MemoryLayout<UInt16>.size
        let pairs = width / 2
        for blockRow in 0..<(height / 2) {
            let topSource = sourceBase + (blockRow * 2) * sourceStride
            let bottomSource = topSource + sourceStride
            let topLuma = lumaBase + (blockRow * 2) * lumaStride
            let bottomLuma = topLuma + lumaStride
            let chromaRow = chromaBase + blockRow * chromaStride
            for pair in 0..<pairs {
                let offset = pair * 8
                let topLeft = signals(
                    blue: topSource[offset],
                    green: topSource[offset + 1],
                    red: topSource[offset + 2]
                )
                let topRight = signals(
                    blue: topSource[offset + 4],
                    green: topSource[offset + 5],
                    red: topSource[offset + 6]
                )
                let bottomLeft = signals(
                    blue: bottomSource[offset],
                    green: bottomSource[offset + 1],
                    red: bottomSource[offset + 2]
                )
                let bottomRight = signals(
                    blue: bottomSource[offset + 4],
                    green: bottomSource[offset + 5],
                    red: bottomSource[offset + 6]
                )
                topLuma[pair * 2] = lumaCode(for: luma(topLeft))
                topLuma[pair * 2 + 1] = lumaCode(for: luma(topRight))
                bottomLuma[pair * 2] = lumaCode(for: luma(bottomLeft))
                bottomLuma[pair * 2 + 1] = lumaCode(for: luma(bottomRight))
                let meanRed = (topLeft.red + topRight.red + bottomLeft.red + bottomRight.red) * 0.25
                let meanGreen = (topLeft.green + topRight.green + bottomLeft.green + bottomRight.green) * 0.25
                let meanBlue = (topLeft.blue + topRight.blue + bottomLeft.blue + bottomRight.blue) * 0.25
                let meanLuma = luma((red: meanRed, green: meanGreen, blue: meanBlue))
                let blueDifference = (meanBlue - meanLuma) / Float(2 * (1 - HDRColorScience.bt2020LumaBlue))
                let redDifference = (meanRed - meanLuma) / Float(2 * (1 - HDRColorScience.bt2020LumaRed))
                chromaRow[pair * 2] = chromaCode(for: blueDifference)
                chromaRow[pair * 2 + 1] = chromaCode(for: redDifference)
            }
        }
    }

    /// Non-linear BT.2020 R'G'B' signals for one BGRA8 pixel.
    private func signals(
        blue: UInt8,
        green: UInt8,
        red: UInt8
        // swiftlint:disable:next large_tuple
    ) -> (red: Float, green: Float, blue: Float) {
        let linearRed = Double(linearLUT[Int(red)])
        let linearGreen = Double(linearLUT[Int(green)])
        let linearBlue = Double(linearLUT[Int(blue)])
        let matrix = HDRColorScience.srgbToBT2020
        return (
            red: signal(linear: matrix.red.0 * linearRed + matrix.red.1 * linearGreen + matrix.red.2 * linearBlue),
            green: signal(linear: matrix.green.0 * linearRed + matrix.green.1 * linearGreen + matrix.green.2 * linearBlue),
            blue: signal(linear: matrix.blue.0 * linearRed + matrix.blue.1 * linearGreen + matrix.blue.2 * linearBlue)
        )
    }

    private func signal(linear: Double) -> Float {
        let clamped = min(max(linear, 0), 1)
        return signalLUT[Int((clamped * 65535).rounded())]
    }

    // swiftlint:disable:next large_tuple
    private func luma(_ signals: (red: Float, green: Float, blue: Float)) -> Float {
        let red = Float(HDRColorScience.bt2020LumaRed)
        let green = Float(HDRColorScience.bt2020LumaGreen)
        let blue = Float(HDRColorScience.bt2020LumaBlue)
        return red * signals.red + green * signals.green + blue * signals.blue
    }

    private func lumaCode(for luma: Float) -> UInt16 {
        let value = HDRColorScience.videoRangeLumaBlack
            + HDRColorScience.videoRangeLumaScale * Double(luma)
        return codedWord(UInt16(min(max(value.rounded(), 64), 940)))
    }

    private func chromaCode(for chroma: Float) -> UInt16 {
        let value = HDRColorScience.videoRangeChromaZero
            + HDRColorScience.videoRangeChromaScale * Double(chroma)
        return codedWord(UInt16(min(max(value.rounded(), 64), 960)))
    }

    /// `kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange` keeps each 10-bit code in the
    /// upper bits of its 16-bit word (`code << 6`), P010-style; the low six bits are
    /// padding. Writing the code into the low bits makes VideoToolbox read only the top
    /// four bits, which encodes a flat 4-bit picture (e.g. 509 -> 448 on readback).
    private func codedWord(_ code: UInt16) -> UInt16 {
        code << 6
    }
}
