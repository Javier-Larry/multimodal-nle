import AppKit
import SwiftUI
import TimelineCore

struct KeyClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var tolerance = 0.2
    @State private var softness = 0.1
    @State private var spill = 0.5
    @State private var useBlue = false
    @State private var sampler = NSColorSampler()

    var body: some View {
        VStack(spacing: 10) {
            chromaSection
        }
        .onAppear(perform: syncKey)
        .onChange(of: clip.id) { _, _ in syncKey() }
        .onChange(of: clip.chromaKey) { _, _ in syncKey() }
    }

    private var chromaSection: some View {
        InspectorSection("色键") {
            Toggle(
                "启用绿幕/蓝幕抠像",
                isOn: Binding(
                    get: { clip.chromaKey != nil },
                    set: { isOn in
                        if isOn {
                            applyKey()
                        } else {
                            model.setSelectedClipChromaKey(nil)
                        }
                    }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(InstrumentColor.mercury.color)

            if clip.chromaKey != nil {
                Picker("幕布颜色", selection: $useBlue) {
                    Text("绿幕").tag(false)
                    Text("蓝幕").tag(true)
                }
                .pickerStyle(.segmented)
                .tint(InstrumentColor.mercury.color)
                .onChange(of: useBlue) { _, _ in applyKey() }
                InspectorSlider("容差", range: 0...1, value: tolerance) { value in
                    tolerance = value
                    applyKey()
                }
                InspectorSlider("边缘软化", range: 0...1, value: softness) { value in
                    softness = value
                    applyKey()
                }
                InspectorSlider("溢色抑制", range: 0...1, value: spill) { value in
                    spill = value
                    applyKey()
                }
                Button {
                    pickScreenColor()
                } label: {
                    Label("屏幕取色", systemImage: "eyedropper")
                        .font(InstrumentTypography.caption)
                }
                .controlSize(.small)
                InspectorHint("在 Cb/Cr 平面计算色度距离，亮度变化不影响键控。")
            } else {
                InspectorHint("打开后对整段画面做色度键；复杂背景请配合遮罩收边。")
            }
        }
    }

    private func applyKey(color override: ClipColorRGB? = nil) {
        let color = override ?? (useBlue ? ClipColorRGB.blue : ClipColorRGB.green)
        guard
            let key = try? ClipChromaKey(
                keyColor: color,
                tolerance: tolerance,
                softness: softness,
                spill: spill
            )
        else {
            model.fail("抠像参数超出范围。")
            return
        }
        model.setSelectedClipChromaKey(key)
    }

    private func pickScreenColor() {
        sampler.show { picked in
            Task { @MainActor in
                guard
                    let color = picked?.usingColorSpace(.sRGB),
                    let rgb = try? ClipColorRGB(
                        red: color.redComponent,
                        green: color.greenComponent,
                        blue: color.blueComponent
                    )
                else {
                    return
                }
                useBlue = rgb.blue > rgb.green
                applyKey(color: rgb)
            }
        }
    }

    private func syncKey() {
        guard let key = clip.chromaKey else {
            useBlue = false
            return
        }
        tolerance = key.tolerance
        softness = key.softness
        spill = key.spill
        useBlue = key.keyColor.blue > key.keyColor.green
    }
}
