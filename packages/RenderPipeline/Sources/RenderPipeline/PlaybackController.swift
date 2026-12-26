import AVFoundation
import TimelineCore

/// Owns the AVPlayer used for timeline preview.
///
/// Timeline edits rebuild the player item; a generation counter drops stale
/// builds when the user edits again before AVFoundation finishes loading.
@MainActor
public final class PlaybackController {
    public let player = AVPlayer()
    public let audioMeter = AudioLevelMeter()

    private let builder = AVCompositionBuilder()
    private var generation = 0

    public init() {}

    public func load(
        plan: CompositionPlan,
        assets: [AssetID: URL],
        seekTo time: RationalTime,
        autoplay: Bool,
        settings: RenderSettings = .previewHD
    ) async throws {
        generation += 1
        let current = generation
        let item = try await builder.makePlayerItem(
            plan: plan,
            assets: assets,
            settings: settings
        )
        guard current == generation else { return }

        audioMeter.reset()
        audioMeter.attach(to: item)
        player.replaceCurrentItem(with: item)
        seek(to: time)
        if autoplay {
            player.play()
        }
    }

    public func seek(to time: RationalTime) {
        player.seek(
            to: MediaTime.cmTime(time),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    public func stop() {
        generation += 1
        player.pause()
        player.replaceCurrentItem(with: nil)
        audioMeter.reset()
    }

    /// Current peak levels for the transport meter.
    public var audioLevels: AudioLevels {
        audioMeter.levels
    }
}
