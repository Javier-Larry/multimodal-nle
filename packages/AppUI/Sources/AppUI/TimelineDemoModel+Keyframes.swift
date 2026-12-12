import Foundation
import TimelineCore

extension ClipTransform {
    func value(for property: ClipTransformProperty) -> Double {
        switch property {
        case .positionX: positionX
        case .positionY: positionY
        case .scale: scale
        case .rotationDegrees: rotationDegrees
        case .opacity: opacity
        }
    }
}

extension TimelineDemoModel {
    public var selectedClipLocalTime: RationalTime {
        guard let clip = selectedClip else { return .zero }
        let offset = halfSecond(max(editTime, 0))
        let start = clip.destRange.start
        guard offset > start else { return .zero }
        let local = (try? offset - start) ?? .zero
        return min(local, clip.destRange.duration)
    }

    public var selectedClipDurationSeconds: Double {
        guard let clip = selectedClip else { return 1 }
        return Double(clip.destRange.duration.num) / Double(clip.destRange.duration.den)
    }

    public func valueRange(
        for property: ClipTransformProperty
    ) -> ClosedRange<Double> {
        switch property {
        case .positionX, .positionY:
            -2...2
        case .scale:
            0.1...3
        case .rotationDegrees:
            -180...180
        case .opacity:
            0...1
        }
    }

    public func animationTrack(
        for property: ClipTransformProperty
    ) -> TransformTrack? {
        selectedClip?.animation?.tracks.first { $0.property == property }
    }

    public func currentValue(for property: ClipTransformProperty) -> Double {
        guard let clip = selectedClip else { return 0 }
        let base = clip.animation?.transform(
            base: clip.transform,
            at: selectedClipLocalTime
        ) ?? clip.transform
        return base.value(for: property)
    }

    public func addKeyframe(for property: ClipTransformProperty) {
        guard let clip = selectedClip else {
            fail("先选中一个片段。")
            return
        }
        let time = selectedClipLocalTime
        let value = currentValue(for: property)
        var keyframes = animationTrack(for: property)?.keyframes ?? []
        if let index = keyframes.firstIndex(where: { $0.time == time }) {
            if let updated = try? TransformKeyframe(
                time: time,
                value: value,
                easing: keyframes[index].easing
            ) {
                keyframes[index] = updated
            }
        } else {
            guard let frame = try? TransformKeyframe(time: time, value: value) else {
                return
            }
            keyframes.append(frame)
        }
        keyframes.sort { $0.time < $1.time }
        apply(keyframes: keyframes, for: property, clip: clip)
    }

    public func removeKeyframe(
        for property: ClipTransformProperty,
        at index: Int
    ) {
        guard
            let clip = selectedClip,
            var keyframes = animationTrack(for: property)?.keyframes,
            keyframes.indices.contains(index)
        else {
            return
        }
        keyframes.remove(at: index)
        apply(keyframes: keyframes, for: property, clip: clip)
    }

    public func updateKeyframe(
        for property: ClipTransformProperty,
        index: Int,
        time: RationalTime,
        value: Double,
        easing: KeyframeEasing
    ) {
        guard
            let clip = selectedClip,
            var keyframes = animationTrack(for: property)?.keyframes,
            keyframes.indices.contains(index)
        else {
            return
        }
        guard
            let updated = try? TransformKeyframe(
                time: time,
                value: value,
                easing: easing
            )
        else {
            fail("关键帧时间或数值超出范围。")
            return
        }
        keyframes[index] = updated
        keyframes.sort { $0.time < $1.time }
        guard Set(keyframes.map(\.time)).count == keyframes.count else {
            fail("同一时间只能有一个关键帧。")
            return
        }
        apply(keyframes: keyframes, for: property, clip: clip)
    }

    public func setKeyframeEasing(
        for property: ClipTransformProperty,
        index: Int,
        easing: KeyframeEasing
    ) {
        guard
            let clip = selectedClip,
            var keyframes = animationTrack(for: property)?.keyframes,
            keyframes.indices.contains(index)
        else {
            return
        }
        let current = keyframes[index]
        guard
            let updated = try? TransformKeyframe(
                time: current.time,
                value: current.value,
                easing: easing
            )
        else {
            return
        }
        keyframes[index] = updated
        apply(keyframes: keyframes, for: property, clip: clip)
    }

    private func apply(
        keyframes: [TransformKeyframe],
        for property: ClipTransformProperty,
        clip: Clip
    ) {
        var tracks = clip.animation?.tracks ?? []
        tracks.removeAll { $0.property == property }
        if !keyframes.isEmpty {
            guard
                let track = try? TransformTrack(
                    property: property,
                    keyframes: keyframes
                )
            else {
                fail("关键帧序列无效。")
                return
            }
            tracks.append(track)
        }
        let animation = tracks.isEmpty
            ? nil
            : (try? ClipAnimation(tracks: tracks))
        setSelectedClipAnimation(animation)
    }
}
