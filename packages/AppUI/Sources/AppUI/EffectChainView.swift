import SwiftUI
import TimelineCore

/// The real M6 render chain, shown as cards. This deliberately replaces the
/// node graph a full NLE would show: the engine has one linear chain, not a DAG.
struct EffectChainView: View {
    let clip: Clip?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("效果链")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(EditorPalette.secondaryText)
            card(
                title: "调色",
                detail: gradeDetail,
                isActive: clip?.color != .identity
            )
            card(
                title: "LUT",
                detail: clip?.lut.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "关闭",
                isActive: clip?.lut != nil
            )
            card(
                title: "色键",
                detail: keyDetail,
                isActive: clip?.chromaKey != nil
            )
            card(
                title: "遮罩",
                detail: maskDetail,
                isActive: !(clip?.masks.isEmpty ?? true)
            )
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8).fill(EditorPalette.panelRaised)
        )
    }

    private func card(
        title: String,
        detail: String,
        isActive: Bool
    ) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isActive ? EditorPalette.accent : Color.white.opacity(0.18))
                .frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.18))
        )
    }

    private var gradeDetail: String {
        guard let color = clip?.color, color != .identity else { return "关闭" }
        return String(
            format: "曝光 %+.2f · 饱和 %.2f",
            color.exposure,
            color.saturation
        )
    }

    private var keyDetail: String {
        guard let key = clip?.chromaKey else { return "关闭" }
        return String(format: "容差 %.2f · 软化 %.2f", key.tolerance, key.softness)
    }

    private var maskDetail: String {
        guard let masks = clip?.masks, !masks.isEmpty else { return "关闭" }
        return "\(masks.count) 个多边形遮罩"
    }
}
