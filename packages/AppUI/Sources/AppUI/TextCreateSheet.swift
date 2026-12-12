import SwiftUI
import TimelineCore

struct TextCreateSheet: View {
    @ObservedObject var model: TimelineDemoModel
    let onClose: () -> Void

    @State private var draft = TextStyleDraft()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "textformat")
                    .foregroundStyle(EditorPalette.accent)
                Text("添加文字")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("取消", action: onClose)
            }
            .padding(12)
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                TextStyleEditor(draft: $draft)
                    .padding(12)
            }
            Divider().overlay(EditorPalette.stroke)
            HStack {
                Spacer()
                Button("添加到时间轴") {
                    do {
                        model.addTextClip(try draft.makeText())
                        onClose()
                    } catch {
                        model.fail("文字内容或样式无效。")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(EditorPalette.accent)
            }
            .padding(12)
        }
        .frame(width: 420, height: 560)
        .background(EditorPalette.background)
    }
}
