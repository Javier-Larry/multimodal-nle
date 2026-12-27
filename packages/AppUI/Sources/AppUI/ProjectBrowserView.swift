// swiftlint:disable file_length
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Resolve-style launch screen: recent projects plus new/open actions. The
// surface is oiled hide with grain; recent projects are contact-sheet plates
// built from real names, paths and dates, never placeholder thumbnails.
// swiftlint:disable:next type_body_length
struct ProjectBrowserView: View {
    @ObservedObject var model: TimelineDemoModel

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 14)
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            heroSeam
            if model.hasRecovery {
                recoveryBanner
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    recentHeader
                    if model.recentProjects.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(model.recentProjects) { project in
                                RecentProjectPlate(project: project) {
                                    model.loadProject(
                                        from: URL(fileURLWithPath: project.path)
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(24)
            }
            footer
        }
        .background {
            InstrumentSurfaceBackground(kind: .chassis, grain: true)
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: model.refreshRecentProjects)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                InstrumentBrassPlate(cornerRadius: 4) {
                    HStack(spacing: 5) {
                        AgentOrbMark(
                            size: 11,
                            tint: InstrumentColor.engraveInk.color
                        )
                        Text("NUCLEUS")
                            .font(InstrumentTypography.mono(10, weight: .bold))
                            .tracking(1.6)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .help("Nucleus · Multimodal NLE")
                Text("Multimodal NLE")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("DeepSeek-native 视频工作站")
                    .font(InstrumentTypography.body)
                    .foregroundStyle(InstrumentColor.linen.color)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background {
            LinearGradient(
                colors: [
                    InstrumentColor.hideRaised.color(opacity: 0.45),
                    InstrumentColor.hideDeep.color(opacity: 0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private var heroSeam: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        InstrumentColor.brass.color(opacity: 0.05),
                        InstrumentColor.brassHi.color(opacity: 0.42),
                        InstrumentColor.brass.color(opacity: 0.05)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private var recentHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            InstrumentSectionTitle(
                title: "最近工程",
                detail: recentCountText
            )
            Button("打开工程…", action: open)
                .buttonStyle(InstrumentSecondaryButtonStyle())
            Button("新建项目", action: model.newProject)
                .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
        }
    }

    private var recentCountText: String? {
        guard !model.recentProjects.isEmpty else { return nil }
        return "\(model.recentProjects.count) 个工程"
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusControl,
                        style: .continuous
                    )
                    .fill(InstrumentColor.recess.color(opacity: 0.82))
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusControl,
                        style: .continuous
                    )
                    .strokeBorder(
                        InstrumentColor.edgeLight.color(opacity: 0.35),
                        lineWidth: 1
                    )
                    Image(systemName: "film.stack")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(InstrumentColor.silver.color)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text("还没有最近工程")
                        .font(InstrumentTypography.title)
                        .foregroundStyle(InstrumentColor.bone.color)
                    Text("新建一个示例项目开始，或打开已有的 .mnle 工程。")
                        .font(InstrumentTypography.body)
                        .foregroundStyle(InstrumentColor.linen.color)
                }
            }
            HStack(spacing: 8) {
                Button("打开工程…", action: open)
                    .buttonStyle(InstrumentSecondaryButtonStyle())
                Button("新建示例项目", action: model.newProject)
                    .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            InstrumentSurfaceBackground(
                kind: .panel,
                cornerRadius: InstrumentMetric.radiusCard
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
            .strokeBorder(InstrumentColor.edgeLight.color(opacity: 0.28), lineWidth: 1)
        }
    }

    private var recoveryBanner: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusControl,
                    style: .continuous
                )
                .fill(InstrumentColor.warning.color(opacity: 0.12))
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusControl,
                    style: .continuous
                )
                .strokeBorder(
                    InstrumentColor.warning.color(opacity: 0.32),
                    lineWidth: 1
                )
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(InstrumentColor.warning.color)
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    InstrumentLamp(
                        color: InstrumentColor.warning,
                        isOn: true,
                        size: 5
                    )
                    Text("有自动保存可以恢复")
                        .font(InstrumentTypography.section)
                        .foregroundStyle(InstrumentColor.bone.color)
                }
                Text("上次自动保存：\(autosaveTimeText)")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.linen.color)
            }
            Spacer(minLength: 12)
            Button("恢复自动保存") {
                model.recoverAutosave()
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
            .help("恢复上次自动保存的工程")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background {
            InstrumentSurfaceBackground(kind: .panel, cornerRadius: 0)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(InstrumentColor.warning.color(opacity: 0.25))
                .frame(height: 1)
        }
    }

    private var autosaveTimeText: String {
        guard let date = model.autosavedAt else { return "未知" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("云端 DeepSeek 生成剪辑意图 · 本地确定性时间轴执行")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
            Spacer(minLength: 12)
            Button("打开工程…", action: open)
                .buttonStyle(InstrumentSecondaryButtonStyle())
            Button("进入编辑器", action: model.newProject)
                .buttonStyle(InstrumentSecondaryButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background {
            InstrumentSurfaceBackground(kind: .panel, cornerRadius: 0)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(InstrumentColor.edgeLight.color(opacity: 0.4))
                .frame(height: 1)
        }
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

/// One recent project as a contact-sheet plate: real metadata only, no carved
/// placeholder frame. The perforation rail is decorative and hidden from
/// accessibility; the plate itself is a single open action.
private struct RecentProjectPlate: View {
    let project: RecentProject
    let onOpen: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onOpen) {
            content
                .padding(.leading, 26)
                .padding(.trailing, 12)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    InstrumentSurfaceBackground(
                        kind: .raised,
                        cornerRadius: InstrumentMetric.radiusCard
                    )
                }
                .overlay(alignment: .leading) {
                    ContactSheetRail()
                }
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusCard,
                        style: .continuous
                    )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusCard,
                        style: .continuous
                    )
                    .strokeBorder(
                        isHovered
                            ? InstrumentColor.mercury.color(opacity: 0.55)
                            : InstrumentColor.edgeLight.color(opacity: 0.24),
                        lineWidth: 1
                    )
                }
                .shadow(
                    color: InstrumentColor.recess.color(opacity: 0.32),
                    radius: isHovered ? 6 : 4,
                    x: 0,
                    y: isHovered ? 3 : 2
                )
                .contentShape(
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusCard,
                        style: .continuous
                    )
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : InstrumentMotion.hover, value: isHovered)
        .help(project.path)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                if let fileKind {
                    Text(fileKind)
                        .font(InstrumentTypography.mono(9, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(InstrumentColor.brassHi.color(opacity: 0.92))
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                        .font(.system(size: 8, weight: .medium))
                    Text(openedAtText)
                        .font(InstrumentTypography.readoutSmall)
                        .monospacedDigit()
                }
                .foregroundStyle(InstrumentColor.smoke.color)
                .help("最近打开 \(openedAtText)")
            }
            Text(project.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(InstrumentColor.smoke.color)
                Text(project.path)
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(InstrumentColor.recess.color(opacity: 0.72))
                    .overlay {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(
                                InstrumentColor.edgeLight.color(opacity: 0.24),
                                lineWidth: 0.5
                            )
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fileKind: String? {
        let ext = URL(fileURLWithPath: project.path)
            .pathExtension
            .uppercased()
        return ext.isEmpty ? nil : ext
    }

    private var openedAtText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: project.openedAt)
    }
}

/// Sprocket-hole edge that turns a card into a contact-sheet plate. Drawn
/// dynamically so plates keep a consistent rhythm at any text height.
private struct ContactSheetRail: View {
    var body: some View {
        Canvas { context, size in
            let hole = CGSize(width: 4, height: 6)
            let step: CGFloat = 13
            let count = max(1, Int((size.height - 10) / step))
            let total = CGFloat(count - 1) * step + hole.height
            let startY = (size.height - total) / 2
            let holeX = (size.width - hole.width) / 2
            for index in 0..<count {
                let rect = CGRect(
                    x: holeX,
                    y: startY + CGFloat(index) * step,
                    width: hole.width,
                    height: hole.height
                )
                let path = Path(roundedRect: rect, cornerRadius: 1.2)
                context.fill(
                    path,
                    with: .color(InstrumentColor.recess.color(opacity: 0.9))
                )
                context.stroke(
                    path,
                    with: .color(InstrumentColor.bone.color(opacity: 0.085)),
                    lineWidth: 0.5
                )
            }
        }
        .frame(width: 14)
        .frame(maxHeight: .infinity)
        .background(InstrumentColor.hideDeep.color(opacity: 0.6))
        .accessibilityHidden(true)
    }
}
