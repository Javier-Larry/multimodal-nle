import AppKit
import SwiftUI
import TimelineCore

struct TextStyleDraft {
    var content = "输入文字"
    var fontName = ""
    var fontSize = 0.1
    var color = Color.white
    var alignment: ClipTextAlignment = .center
    var strokeWidth = 0.0
    var strokeColor = Color.black
    var hasBackground = false
    var backgroundColor = Color.black
    var backgroundOpacity = 0.6

    init(text: ClipText? = nil) {
        guard let text else { return }
        content = text.content
        fontName = text.fontName ?? ""
        fontSize = text.fontSize
        color = text.color.swiftUIColor
        alignment = text.alignment
        strokeWidth = text.strokeWidth
        strokeColor = text.strokeColor.swiftUIColor
        if let background = text.backgroundColor {
            hasBackground = true
            backgroundColor = background.swiftUIColor
        }
        backgroundOpacity = text.backgroundOpacity
    }

    func makeText() throws -> ClipText {
        try ClipText(
            content: content,
            fontName: fontName.trimmingCharacters(in: .whitespaces).isEmpty
                ? nil
                : fontName,
            fontSize: fontSize,
            color: color.clipRGB,
            alignment: alignment,
            strokeWidth: strokeWidth,
            strokeColor: strokeColor.clipRGB,
            backgroundColor: hasBackground ? backgroundColor.clipRGB : nil,
            backgroundOpacity: backgroundOpacity
        )
    }
}

struct TextStyleEditor: View {
    @Binding var draft: TextStyleDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("内容")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(EditorPalette.secondaryText)
            TextEditor(text: $draft.content)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .frame(height: 70)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.black.opacity(0.25))
                )
            HStack {
                TextField("字体（留空系统字体）", text: $draft.fontName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10))
                ColorPicker("颜色", selection: $draft.color)
                    .font(.system(size: 10))
            }
            InspectorSlider(
                "字号（画面高度比例）",
                range: 0.02...0.4,
                value: draft.fontSize
            ) { draft.fontSize = $0 }
            Picker("对齐", selection: $draft.alignment) {
                Text("左").tag(ClipTextAlignment.left)
                Text("中").tag(ClipTextAlignment.center)
                Text("右").tag(ClipTextAlignment.right)
            }
            .pickerStyle(.segmented)
            HStack {
                InspectorSlider(
                    "描边",
                    range: 0...0.1,
                    value: draft.strokeWidth
                ) { draft.strokeWidth = $0 }
                ColorPicker("描边色", selection: $draft.strokeColor)
                    .font(.system(size: 10))
            }
            Toggle("背景块", isOn: $draft.hasBackground)
                .toggleStyle(.switch)
                .controlSize(.small)
            if draft.hasBackground {
                HStack {
                    ColorPicker("背景色", selection: $draft.backgroundColor)
                        .font(.system(size: 10))
                    InspectorSlider(
                        "背景透明度",
                        range: 0...1,
                        value: draft.backgroundOpacity
                    ) { draft.backgroundOpacity = $0 }
                }
            }
        }
    }
}

struct TextClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var draft = TextStyleDraft()
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 10) {
            if clip.sourceKind == .text, clip.text != nil {
                InspectorSection("文字样式") {
                    TextStyleEditor(draft: $draft)
                    Button("应用文字修改") {
                        apply()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(EditorPalette.accent)
                    .controlSize(.small)
                }
            } else {
                InspectorHint("选中文字片段后可在这里编辑内容与样式。")
            }
        }
        .onAppear(perform: sync)
        .onChange(of: clip.id) { _, _ in sync() }
        .onChange(of: clip.text) { _, _ in sync() }
    }

    private func apply() {
        do {
            model.updateSelectedText(try draft.makeText())
        } catch {
            model.fail("文字内容或样式无效。")
        }
    }

    private func sync() {
        guard !loaded || clip.text != draft.makeTextOrNil() else { return }
        draft = TextStyleDraft(text: clip.text)
        loaded = true
    }
}

private extension TextStyleDraft {
    func makeTextOrNil() -> ClipText? {
        try? makeText()
    }
}

extension ClipColorRGB {
    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }
}

extension Color {
    var clipRGB: ClipColorRGB {
        let color = NSColor(self).usingColorSpace(.sRGB)
            ?? NSColor.white
        return (try? ClipColorRGB(
            red: color.redComponent,
            green: color.greenComponent,
            blue: color.blueComponent
        )) ?? .white
    }
}
