import RenderPipeline
import TimelineCore

extension ClipBlendMode {
    var editorTitle: String {
        switch self {
        case .normal:
            "正常"
        case .add:
            "相加"
        case .multiply:
            "正片叠底"
        case .screen:
            "滤色"
        }
    }
}

extension TransitionKind {
    var editorTitle: String {
        switch self {
        case .crossDissolve:
            "叠化"
        case .wipe:
            "擦除"
        case .slide:
            "滑动"
        }
    }
}

extension ClipMask {
    var editorTitle: String {
        isInverted ? "反转遮罩" : "遮罩"
    }
}

extension ClipTransformProperty {
    var editorTitle: String {
        switch self {
        case .positionX:
            "位置 X"
        case .positionY:
            "位置 Y"
        case .scale:
            "缩放"
        case .rotationDegrees:
            "旋转"
        case .opacity:
            "不透明度"
        }
    }
}

extension ExportPreset {
    var editorTitle: String {
        switch self {
        case .douyinVertical:
            "抖音 1080×1920"
        case .xiaohongshu:
            "小红书 1080×1440"
        case .youtube:
            "YouTube 1080p"
        case .bilibili:
            "B 站 1080p"
        case .wechatChannels:
            "视频号 1080×1920"
        case .proResArchive:
            "ProRes 归档"
        }
    }
}

extension KeyframeEasing {
    var editorTitle: String {
        switch self {
        case .linear:
            "线性"
        case .easeIn:
            "缓入"
        case .easeOut:
            "缓出"
        case .easeInOut:
            "缓入缓出"
        }
    }
}
