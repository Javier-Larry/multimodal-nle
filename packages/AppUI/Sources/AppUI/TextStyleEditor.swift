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
    var hasGradient = false
    var gradientEndColor = Color(red: 1, green: 0.55, blue: 0.2)
    var verticalAlignment: ClipTextVerticalAlignment = .center
    var backgroundCornerRadius = 0.25
    var backgroundPadding = 0.3
    var hasShadow = false
    var shadowColor = Color.black
    var shadowOpacity = 0.6
    var shadowBlur = 0.08
    var shadowOffsetX = 0.0
    var shadowOffsetY = -0.04
    var lineSpacing = 0.06
    var kerning = 0.0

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
        hasGradient = text.gradientEndColor != nil
        if let gradient = text.gradientEndColor {
            gradientEndColor = gradient.swiftUIColor
        }
        verticalAlignment = text.verticalAlignment
        backgroundCornerRadius = text.backgroundCornerRadius
        backgroundPadding = text.backgroundPadding
        hasShadow = text.shadowOpacity > 0
        shadowColor = text.shadowColor.swiftUIColor
        shadowOpacity = text.shadowOpacity > 0 ? text.shadowOpacity : 0.6
        shadowBlur = text.shadowBlur
        shadowOffsetX = text.shadowOffsetX
        shadowOffsetY = text.shadowOffsetY
        lineSpacing = text.lineSpacing
        kerning = text.kerning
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
            backgroundOpacity: backgroundOpacity,
            gradientEndColor: hasGradient ? gradientEndColor.clipRGB : nil,
            verticalAlignment: verticalAlignment,
            backgroundCornerRadius: backgroundCornerRadius,
            backgroundPadding: backgroundPadding,
            shadowColor: shadowColor.clipRGB,
            shadowOpacity: hasShadow ? shadowOpacity : 0,
            shadowBlur: shadowBlur,
            shadowOffsetX: shadowOffsetX,
            shadowOffsetY: shadowOffsetY,
            lineSpacing: lineSpacing,
            kerning: kerning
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
            Picker("垂直对齐", selection: $draft.verticalAlignment) {
                Text("上").tag(ClipTextVerticalAlignment.top)
                Text("中").tag(ClipTextVerticalAlignment.center)
                Text("下").tag(ClipTextVerticalAlignment.bottom)
            }
            .pickerStyle(.segmented)
            Toggle("渐变填充", isOn: $draft.hasGradient)
                .toggleStyle(.switch)
                .controlSize(.small)
            if draft.hasGradient {
                ColorPicker("渐变终点色", selection: $draft.gradientEndColor)
                    .font(.system(size: 10))
            }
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
                InspectorSlider(
                    "背景圆角（字号比例）",
                    range: 0...2,
                    value: draft.backgroundCornerRadius
                ) { draft.backgroundCornerRadius = $0 }
                InspectorSlider(
                    "背景内边距（字号比例）",
                    range: 0...2,
                    value: draft.backgroundPadding
                ) { draft.backgroundPadding = $0 }
            }
            Toggle("阴影", isOn: $draft.hasShadow)
                .toggleStyle(.switch)
                .controlSize(.small)
            if draft.hasShadow {
                ColorPicker("阴影色", selection: $draft.shadowColor)
                    .font(.system(size: 10))
                InspectorSlider(
                    "阴影不透明度",
                    range: 0...1,
                    value: draft.shadowOpacity
                ) { draft.shadowOpacity = $0 }
                InspectorSlider(
                    "阴影模糊（字号比例）",
                    range: 0...1,
                    value: draft.shadowBlur
                ) { draft.shadowBlur = $0 }
                InspectorSlider(
                    "阴影水平偏移（字号比例）",
                    range: -0.5...0.5,
                    value: draft.shadowOffsetX
                ) { draft.shadowOffsetX = $0 }
                InspectorSlider(
                    "阴影垂直偏移（字号比例）",
                    range: -0.5...0.5,
                    value: draft.shadowOffsetY
                ) { draft.shadowOffsetY = $0 }
            }
            InspectorSlider(
                "行距（字号比例）",
                range: 0...1,
                value: draft.lineSpacing
            ) { draft.lineSpacing = $0 }
            InspectorSlider(
                "字距（字号比例）",
                range: -0.2...1,
                value: draft.kerning
            ) { draft.kerning = $0 }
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
