import SwiftUI
import TimelineCore

struct TextCreateSheet: View {
    @ObservedObject var model: TimelineDemoModel
    let onClose: () -> Void

    @State private var draft = TextStyleDraft()

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(EditorPalette.stroke)
                .frame(height: 1)
            ScrollView {
                TextStyleEditor(draft: $draft)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .instrumentSurface(
                        .panel,
                        cornerRadius: InstrumentMetric.radiusCard
                    )
                    .padding(14)
            }
            Rectangle()
                .fill(EditorPalette.stroke)
                .frame(height: 1)
            footer
        }
        .frame(width: 420, height: 560)
        .background(
            InstrumentSurfaceBackground(kind: .chassis, grain: true)
        )
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "textformat")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(InstrumentColor.mercury.color)
                .frame(width: 26, height: 26)
                .background(
                    InstrumentSurfaceBackground(
                        kind: .recessed,
                        cornerRadius: InstrumentMetric.radiusControl
                    )
                )
            Text("添加文字")
                .font(InstrumentTypography.title)
                .foregroundStyle(InstrumentColor.bone.color)
            Spacer()
            Button("取消", action: onClose)
                .buttonStyle(InstrumentQuietButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(InstrumentColor.hideDeep.color)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Spacer()
            Button("添加到时间轴") {
                do {
                    model.addTextClip(try draft.makeText())
                    onClose()
                } catch {
                    model.fail("文字内容或样式无效。")
                }
            }
            .buttonStyle(InstrumentPrimaryButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(InstrumentColor.hideDeep.color)
    }
}
