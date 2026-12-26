// swiftlint:disable closure_parameter_position cyclomatic_complexity
@preconcurrency import AVFoundation
import AudioToolbox
import Foundation
import os

public struct AudioLevels: Sendable, Equatable {
    public let left: Float
    public let right: Float

    public static let silent = AudioLevels(left: 0, right: 0)

    /// Linear peak converted to a 0...1 display value with a -60 dB floor.
    public var displayLeft: Float { Self.display(left) }
    public var displayRight: Float { Self.display(right) }

    private static func display(_ value: Float) -> Float {
        guard value > 0, value.isFinite else { return 0 }
        let decibels = 20 * log10(value)
        return min(max((decibels + 60) / 60, 0), 1)
    }
}

/// Real-time peak meter fed by an `MTAudioProcessingTap` attached to the
/// player's audio mix. The audio thread only writes two floats; UI reads them
/// on its own timer and never blocks decoding.
public final class AudioLevelMeter: @unchecked Sendable {
    private struct State {
        var levels = AudioLevels.silent
        var channelCount = 2
        var isNonInterleaved = true
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private var tap: MTAudioProcessingTap?
    private lazy var callbacks: MTAudioProcessingTapCallbacks = {
        let clientInfo = Unmanaged.passRetained(self).toOpaque()
        return MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: clientInfo,
            init: tapInit,
            finalize: tapFinalize,
            prepare: tapPrepare,
            unprepare: tapUnprepare,
            process: tapProcess
        )
    }()

    public init() {}

    public var levels: AudioLevels {
        state.withLock { $0.levels }
    }

    public var currentTap: MTAudioProcessingTap? {
        if let tap { return tap }
        var created: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &created
        )
        if status == noErr, let created {
            tap = created
            return created
        }
        return nil
    }

    public func reset() {
        state.withLock { $0.levels = .silent }
    }

    /// Attaches the meter tap to every input parameter of a player item,
    /// creating a mix when the item currently has none.
    @MainActor
    public func attach(to item: AVPlayerItem) {
        guard let processor = currentTap else { return }
        if let mix = item.audioMix as? AVMutableAudioMix,
           !mix.inputParameters.isEmpty {
            for parameters in mix.inputParameters {
                if let mutable = parameters as? AVMutableAudioMixInputParameters {
                    mutable.audioTapProcessor = processor
                }
            }
            return
        }
        guard let track = item.asset.tracks(withMediaType: .audio).first else {
            return
        }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = processor
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
    }

    fileprivate func update(levels: AudioLevels) {
        state.withLock { $0.levels = levels }
    }

    fileprivate func configure(
        channelCount: Int,
        isNonInterleaved: Bool
    ) {
        state.withLock {
            $0.channelCount = max(channelCount, 1)
            $0.isNonInterleaved = isNonInterleaved
        }
    }

    fileprivate func channels() -> (count: Int, nonInterleaved: Bool) {
        state.withLock { ($0.channelCount, $0.isNonInterleaved) }
    }

    /// Peak of two channel arrays, shared by tests and callers with PCM.
    public static func peaks(left: [Float], right: [Float]) -> AudioLevels {
        let leftPeak = left.reduce(Float(0)) { max($0, abs($1)) }
        let rightPeak = right.reduce(Float(0)) { max($0, abs($1)) }
        return AudioLevels(left: leftPeak, right: rightPeak)
    }

    /// Pure peak computation used by the tap and by unit tests.
    static func peakLevels(
        buffers: UnsafeMutableAudioBufferListPointer,
        channelCount: Int
    ) -> AudioLevels {
        var left: Float = 0
        var right: Float = 0
        if buffers.count >= 2 {
            for (index, buffer) in buffers.enumerated() {
                guard let data = buffer.mData else { continue }
                let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                let samples = data.assumingMemoryBound(to: Float.self)
                var peak: Float = 0
                for position in 0..<count {
                    peak = max(peak, abs(samples[position]))
                }
                if index == 0 {
                    left = peak
                } else if index == 1 {
                    right = peak
                }
            }
        } else if buffers.count == 1, let data = buffers[0].mData {
            let count = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
            let samples = data.assumingMemoryBound(to: Float.self)
            if channelCount <= 1 {
                var peak: Float = 0
                for position in 0..<count {
                    peak = max(peak, abs(samples[position]))
                }
                left = peak
                right = peak
            } else {
                var even: Float = 0
                var odd: Float = 0
                for position in 0..<count {
                    let value = abs(samples[position])
                    if position % 2 == 0 {
                        even = max(even, value)
                    } else {
                        odd = max(odd, value)
                    }
                }
                left = even
                right = odd
            }
        }
        return AudioLevels(left: left, right: right)
    }
}

private let tapInit: MTAudioProcessingTapInitCallback = {
    _, clientInfo, tapStorageOut in
    tapStorageOut.pointee = clientInfo
}

private let tapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    let storage = MTAudioProcessingTapGetStorage(tap)
    Unmanaged<AudioLevelMeter>.fromOpaque(storage).release()
}

private let tapPrepare: MTAudioProcessingTapPrepareCallback = {
    tap,
    _,
    processingFormat in
    let storage = MTAudioProcessingTapGetStorage(tap)
    let meter = Unmanaged<AudioLevelMeter>.fromOpaque(storage).takeUnretainedValue()
    let format = processingFormat.pointee
    let nonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
    meter.configure(
        channelCount: Int(format.mChannelsPerFrame),
        isNonInterleaved: nonInterleaved
    )
}

private let tapUnprepare: MTAudioProcessingTapUnprepareCallback = { _ in }

private let tapProcess: MTAudioProcessingTapProcessCallback = {
    tap,
    numberFrames,
    _,
    bufferListInOut,
    numberFramesOut,
    flagsOut in
    let status = MTAudioProcessingTapGetSourceAudio(
        tap,
        numberFrames,
        bufferListInOut,
        flagsOut,
        nil,
        numberFramesOut
    )
    guard status == noErr else { return }
    let storage = MTAudioProcessingTapGetStorage(tap)
    let meter = Unmanaged<AudioLevelMeter>.fromOpaque(storage).takeUnretainedValue()
    let channels = meter.channels()
    let buffers = UnsafeMutableAudioBufferListPointer(bufferListInOut)
    let levels = AudioLevelMeter.peakLevels(
        buffers: buffers,
        channelCount: channels.count
    )
    meter.update(levels: levels)
}

// swiftlint:enable closure_parameter_position cyclomatic_complexity
