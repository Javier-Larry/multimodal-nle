import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Editor shell with Resolve-style pages, media pool, viewer, inspector, and a
/// custom-drawn timeline. SwiftUI owns chrome; the timeline stays AppKit.
public struct TimelineDemoView: View {
    @StateObject private var model = TimelineDemoModel()
    @StateObject private var assistantSettings = LLMSettingsStore()
    @State private var showsTextSheet = false
    @State private var showsStickerSheet = false

    public init() {}

    public var body: some View {
        Group {
            if model.isBrowsingProjects {
                ProjectBrowserView(model: model)
            } else {
                editor
            }
        }
        .background { EditorDeskBackdrop() }
        .tint(InstrumentColor.mercury.color)
        .preferredColorScheme(.dark)
        .onAppear {
            model.startAutosave()
        }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            EditorToolbar(
                model: model,
                onImport: chooseVideo,
                onAddText: { showsTextSheet = true },
                onAddSticker: { showsStickerSheet = true },
                onBrowseProjects: model.browseProjects,
                onSave: saveProject,
                onSaveAs: saveProjectAs
            )
            divider
            pageContent
            divider
            EditorStatusBar(model: model)
            EditorPageSwitcher(model: model)
        }
        .sheet(isPresented: $model.showsHelp) {
            HelpPanelView { model.showsHelp = false }
        }
        .sheet(isPresented: $showsTextSheet) {
            TextCreateSheet(model: model) { showsTextSheet = false }
        }
        .sheet(isPresented: $showsStickerSheet) {
            StickerLibraryView(model: model) { showsStickerSheet = false }
        }
        .overlay {
            if model.page == .edit, !model.hasSeenOnboarding {
                OnboardingOverlay(model: model)
            }
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        switch model.page {
        case .edit:
            editPage
        case .audio:
            AudioPage(model: model)
        case .color:
            ColorPage(model: model)
        case .deliver:
            DeliverPage(model: model)
        case .assistant:
            AssistantPage(model: model, settings: assistantSettings)
        }
    }

    private var editPage: some View {
        VStack(spacing: 0) {
            HSplitView {
                MediaLibraryView(model: model, onImport: chooseVideo)
                    .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
                PreviewPane(model: model)
                    .frame(minWidth: 520)
                rightPanel
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 460)
            }
            .frame(minHeight: 290, idealHeight: 360)
            divider
            TimelinePane(model: model)
                .frame(minHeight: 300)
        }
    }

    @ViewBuilder
    private var rightPanel: some View {
        if model.showsAssistant {
            AssistantPanel(model: model, settings: assistantSettings)
        } else {
            ClipInspectorView(model: model)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        InstrumentColor.recess.color(opacity: 0.85),
                        InstrumentColor.edgeLight.color(opacity: 0.35)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(height: 1)
    }

    private func chooseVideo() {
        let panel = NSOpenPanel()
        panel.title = "导入媒体"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [
            .movie, .mpeg4Movie, .quickTimeMovie, .audio
        ] + StillAssetSupport.imageOpenTypes
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if TimelineDemoModel.isAudioFile(url) {
            Task { await model.importMusic(from: url) }
        } else if StillAssetSupport.isImage(url) {
            model.importImage(from: url)
        } else {
            Task { await model.importVideo(from: url) }
        }
    }

    private func saveProject() {
        if let url = model.projectURL {
            model.saveProject(to: url)
        } else {
            saveProjectAs()
        }
    }

    private func saveProjectAs() {
        let panel = NSSavePanel()
        panel.title = "保存工程"
        panel.nameFieldStringValue = "Untitled.mnle"
        panel.allowedContentTypes = [UTType(filenameExtension: "mnle") ?? .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.saveProject(to: url)
    }
}

/// Warm desk behind the stacked chrome. The shell panels are opaque, so this
/// mostly shows through split gaps, sheets and window edges.
private struct EditorDeskBackdrop: View {
    var body: some View {
        ZStack {
            InstrumentColor.desk.color
            RadialGradient(
                colors: [
                    InstrumentColor.hideBase.color(opacity: 0.65),
                    InstrumentColor.desk.color.opacity(0)
                ],
                center: UnitPoint(x: 0.5, y: 0.08),
                startRadius: 10,
                endRadius: 720
            )
            LinearGradient(
                colors: [
                    InstrumentColor.bone.color(opacity: 0.02),
                    Color.clear,
                    InstrumentColor.recess.color(opacity: 0.32)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }
}
