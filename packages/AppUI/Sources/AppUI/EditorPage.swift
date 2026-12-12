import Foundation

/// Top-level workspaces, mirroring the page model of a desktop NLE.
public enum EditorPage: String, CaseIterable, Identifiable, Sendable {
    case edit
    case audio
    case color
    case deliver
    case assistant

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .edit:
            "剪辑"
        case .audio:
            "音频"
        case .color:
            "调色"
        case .deliver:
            "交付"
        case .assistant:
            "AI 对话"
        }
    }

    public var icon: String {
        switch self {
        case .edit:
            "scissors"
        case .audio:
            "waveform"
        case .color:
            "circle.grid.cross"
        case .deliver:
            "square.and.arrow.up"
        case .assistant:
            "bubble.left.and.bubble.right"
        }
    }
}
