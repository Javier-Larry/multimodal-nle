import SwiftUI

struct EditorPageSwitcher: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        HStack(spacing: 4) {
            Spacer()
            ForEach(EditorPage.allCases) { page in
                Button {
                    model.page = page
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: page.icon)
                            .font(.system(size: 12))
                        Text(page.title)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(
                                model.page == page
                                    ? EditorPalette.accentSoft
                                    : Color.clear
                            )
                    )
                    .foregroundStyle(
                        model.page == page
                            ? EditorPalette.accent
                            : Color.white.opacity(0.55)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.vertical, 5)
        .background(EditorPalette.panel)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(EditorPalette.stroke)
                .frame(height: 1)
        }
    }
}
