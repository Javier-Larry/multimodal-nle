import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Resolve-style launch screen: recent projects plus new/open actions.
struct ProjectBrowserView: View {
    @ObservedObject var model: TimelineDemoModel

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 14)
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(EditorPalette.stroke)
            if model.hasRecovery {
                recoveryBanner
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("最近工程")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(EditorPalette.secondaryText)
                        Spacer()
                        Button("打开工程…", action: open)
                        Button("新建项目", action: model.newProject)
                            .buttonStyle(.borderedProminent)
                            .tint(EditorPalette.accent)
                    }
                    if model.recentProjects.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(model.recentProjects) { project in
                                recentCard(project)
                            }
                        }
                    }
                }
                .padding(24)
            }
            footer
        }
        .background(EditorPalette.background)
        .preferredColorScheme(.dark)
        .onAppear(perform: model.refreshRecentProjects)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "timeline.selection")
                .font(.system(size: 22))
                .foregroundStyle(EditorPalette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Multimodal NLE")
                    .font(.system(size: 18, weight: .semibold))
                Text("AI-first 视频工作站")
                    .font(.system(size: 11))
                    .foregroundStyle(EditorPalette.secondaryText)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("还没有最近工程")
                .font(.system(size: 13, weight: .medium))
            Text("新建一个示例项目开始，或打开已有的 .mnle 工程。")
                .font(.system(size: 11))
                .foregroundStyle(EditorPalette.tertiaryText)
            HStack(spacing: 8) {
                Button("打开工程…", action: open)
                Button("新建示例项目", action: model.newProject)
                    .buttonStyle(.borderedProminent)
                    .tint(EditorPalette.accent)
            }
            .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10).fill(EditorPalette.panel)
        )
    }

    private func recentCard(_ project: RecentProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 8)
                .fill(EditorPalette.panelRaised)
                .frame(height: 118)
                .overlay {
                    Image(systemName: "film.stack")
                        .font(.system(size: 24))
                        .foregroundStyle(EditorPalette.tertiaryText)
                }
            Text(project.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            Text(project.path)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(EditorPalette.tertiaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10).fill(EditorPalette.panel)
        )
        .onTapGesture {
            model.loadProject(from: URL(fileURLWithPath: project.path))
        }
    }

    private var recoveryBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(EditorPalette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("有自动保存可以恢复")
                    .font(.system(size: 11, weight: .medium))
                Text("上次自动保存：\(autosaveTimeText)")
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.tertiaryText)
            }
            Spacer()
            Button("恢复自动保存") {
                model.recoverAutosave()
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(EditorPalette.accentSoft.opacity(0.4))
    }

    private var autosaveTimeText: String {
        guard let date = model.autosavedAt else { return "未知" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private var footer: some View {
        HStack {
            Text("工具链全部在仓库内 · 本地优先")
                .font(.system(size: 10))
                .foregroundStyle(EditorPalette.tertiaryText)
            Spacer()
            Button("打开工程…", action: open)
            Button("进入编辑器", action: model.newProject)
        }
        .controlSize(.small)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(EditorPalette.panel)
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.title = "打开工程"
        panel.allowedContentTypes = [
            UTType(filenameExtension: "mnle") ?? .json
        ]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.loadProject(from: url)
    }
}
