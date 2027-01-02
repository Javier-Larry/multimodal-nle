import Foundation

extension TimelineModelError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion:
            "工程版本不受支持。"
        case .nonPositiveFrameRate:
            "帧率必须大于 0。"
        case .duplicateSequenceID, .duplicateTrackID, .duplicateClipID,
            .duplicateMarkerID:
            "工程中存在重复的序列、轨道、片段或标记 ID。"
        case .emptySourceRange:
            "片段源区间为空。"
        case .clipDurationMismatch:
            "片段源时长与目标时长不匹配。"
        case .overlappingClips:
            "片段发生重叠。"
        case .invalidTransform:
            "画面变换参数无效。"
        case .invalidTransition:
            "转场参数无效。"
        case .invalidSpeed:
            "变速参数无效。"
        case .invalidAnimation:
            "关键帧动画参数无效（超出片段时长）。"
        case .invalidAudio:
            "音频参数无效（增益、淡化或关键帧越界）。"
        case .invalidColor:
            "调色参数无效。"
        case .invalidLUT:
            "LUT 参数无效。"
        case .invalidChromaKey:
            "抠像参数无效。"
        case .invalidMask:
            "遮罩参数无效。"
        case .invalidText:
            "文字参数无效。"
        case .invalidEffect:
            "特效参数无效（类型错误或数值越界）。"
        case .invalidNestedSequence:
            "嵌套序列参数无效。"
        case .nestedClipOnAudioTrack:
            "音频轨上不能放嵌套序列片段。"
        case .invalidNestedTransition:
            "嵌套片段转场无效。"
        case .sequenceReferenceMissing:
            "引用的序列不存在。"
        case .nestedSequenceCycle:
            "嵌套序列存在循环引用。"
        case .nestedSequenceTooDeep:
            "嵌套序列层级过深。"
        case .nestedSequenceWindowOutOfRange:
            "嵌套序列窗口越界。"
        }
    }
}
