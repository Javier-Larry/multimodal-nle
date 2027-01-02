import Foundation

/// A single GPU frame effect. These are pure kernel descriptions: they do not
/// touch the timeline schema and can be applied to any BGRA8 frame buffer.
public enum FrameEffect: Equatable, Sendable {
    case blur(radius: Double)
    case sharpen(amount: Double)
    case glow(radius: Double, intensity: Double)
    case vignette(strength: Double)
    case grain(intensity: Double, seed: UInt32 = 0)
    case pixelate(blockSize: Int)
    case halftone(cellSize: Double, angle: Double = 0)
    case edgeDetect(strength: Double)
    case chromaticAberration(offset: Double)
}

public enum FrameEffectError: Error, Equatable, LocalizedError, Sendable {
    case deviceUnavailable
    case shaderCompilationFailed
    case pipelineCreationFailed(String)
    case textureCreationFailed
    case bufferCreationFailed
    case unsupportedPixelFormat
    case invalidParameter(FrameEffect)
    case commandFailed

    public var errorDescription: String? {
        switch self {
        case .deviceUnavailable:
            "找不到可用的 Metal 设备。"
        case .shaderCompilationFailed:
            "特效着色器编译失败。"
        case let .pipelineCreationFailed(name):
            "特效管线创建失败：\(name)"
        case .textureCreationFailed:
            "无法从帧缓冲创建 Metal 纹理。"
        case .bufferCreationFailed:
            "无法创建特效输出帧缓冲。"
        case .unsupportedPixelFormat:
            "特效只支持 32BGRA 帧缓冲。"
        case let .invalidParameter(effect):
            "特效参数无效：\(effect)"
        case .commandFailed:
            "Metal 特效命令执行失败。"
        }
    }
}

enum FrameEffectValidation {
    static func check(_ effects: [FrameEffect]) throws(FrameEffectError) {
        for effect in effects {
            guard isValid(effect) else {
                throw FrameEffectError.invalidParameter(effect)
            }
        }
    }

    private static func bounded(_ value: Double, _ range: ClosedRange<Double>) -> Bool {
        value.isFinite && range.contains(value)
    }

    private static func isValid(_ effect: FrameEffect) -> Bool {
        switch effect {
        case let .blur(radius):
            bounded(radius, 0...64)
        case let .sharpen(amount):
            bounded(amount, 0...4)
        case let .glow(radius, intensity):
            bounded(radius, 0...32) && bounded(intensity, 0...4)
        case let .vignette(strength):
            bounded(strength, 0...1)
        case let .grain(intensity, _):
            bounded(intensity, 0...1)
        case let .pixelate(blockSize):
            (1...64).contains(blockSize)
        case let .halftone(cellSize, angle):
            bounded(cellSize, 2...64) && angle.isFinite
        case let .edgeDetect(strength):
            bounded(strength, 0...1)
        case let .chromaticAberration(offset):
            bounded(offset, 0...32)
        }
    }
}
