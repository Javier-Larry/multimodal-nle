import Foundation

extension TimelineDemoModel {
    /// The four L1 edits exposed by the demo. Title and hint are UI copy; the
    /// semantics live in `TimelineCore`.
    public enum Operation: String, CaseIterable, Identifiable, Sendable {
        case insert
        case overwrite
        case ripple
        case trim

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .insert: "插入"
            case .overwrite: "覆盖"
            case .ripple: "波纹删除"
            case .trim: "修剪"
            }
        }

        public var hint: String {
            switch self {
            case .insert: "在编辑点插入 2 秒片段，后面的片段右移。"
            case .overwrite: "用 2 秒片段覆盖编辑点后的内容，后面的片段不动。"
            case .ripple: "删除编辑点后的 2 秒并合拢空隙，后面的片段左移。"
            case .trim: "把选中的片段末尾缩短 1 秒。"
            }
        }
    }
}
