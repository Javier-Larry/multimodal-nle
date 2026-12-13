import Foundation

/// Finds sentence indices that read like tutorial steps. It is a deterministic
/// text heuristic, not an LLM: explicit markers win, otherwise we fall back to
/// a fixed cadence so a tutorial always has chapters.
public enum TutorialStepDetector {
    static let markers = [
        "首先",
        "第一步",
        "第二步",
        "第三步",
        "第四步",
        "第五步",
        "然后",
        "接下来",
        "接着",
        "最后"
    ]

    public static func indices(
        texts: [String],
        fallbackStride: Int = 3
    ) -> [Int] {
        guard !texts.isEmpty else { return [] }
        let explicit = texts.indices.filter { index in
            markers.contains { marker in
                texts[index].contains(marker)
            }
        }
        if !explicit.isEmpty {
            return explicit
        }
        return Array(stride(
            from: 0,
            to: texts.count,
            by: max(1, fallbackStride)
        ))
    }
}
