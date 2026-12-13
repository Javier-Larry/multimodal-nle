import SwiftUI
import TimelineCore

struct ColorClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var lutPath = ""
    @State private var lutGrid = 16
    @State private var lutStrength = 1.0

    var body: some View {
        VStack(spacing: 10) {
            InspectorSection("基础调色") {
                InspectorSlider("曝光", range: -2...2, value: clip.color.exposure) {
                    updateColor(exposure: $0)
                }
                InspectorSlider("对比度", range: -1...1, value: clip.color.contrast) {
                    updateColor(contrast: $0)
                }
                InspectorSlider("饱和度", range: 0...2, value: clip.color.saturation) {
                    updateColor(saturation: $0)
                }
                InspectorSlider("色温", range: -1...1, value: clip.color.temperature) {
                    updateColor(temperature: $0)
                }
                InspectorSlider("色调", range: -1...1, value: clip.color.tint) {
                    updateColor(tint: $0)
                }
                Button("重置调色") {
                    model.setSelectedClipColor(.identity)
                }
                .controlSize(.small)
            }
            shadowHighlightSection
            lutSection
        }
        .onAppear(perform: syncLUT)
        .onChange(of: clip.id) { _, _ in syncLUT() }
        .onChange(of: clip.lut) { _, _ in syncLUT() }
    }

    private var shadowHighlightSection: some View {
        InspectorSection("Lift / Gamma / Gain") {
            rgbControls(
                "阴影 Lift",
                color: clip.color.lift,
                range: -0.5...0.5
            ) { red, green, blue in
                updateColor(
                    lift: try? ColorGradeRGB(
                        red: red,
                        green: green,
                        blue: blue
                    )
                )
            }
            rgbControls(
                "中间调 Gamma",
                color: clip.color.gamma,
                range: 0.4...2
            ) { red, green, blue in
                updateColor(
                    gamma: try? ColorGradeRGB(
                        red: red,
                        green: green,
                        blue: blue
                    )
                )
            }
            rgbControls(
                "高光 Gain",
                color: clip.color.gain,
                range: 0.4...2
            ) { red, green, blue in
                updateColor(
                    gain: try? ColorGradeRGB(
                        red: red,
                        green: green,
                        blue: blue
                    )
                )
            }
            InspectorHint("三组各通道独立；中性值：Lift 0，Gamma/Gain 1。")
        }
    }

    private func rgbControls(
        _ title: String,
        color: ColorGradeRGB,
        range: ClosedRange<Double>,
        onChange: @escaping (Double, Double, Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
            InspectorSlider("R", range: range, value: color.red) {
                onChange($0, color.green, color.blue)
            }
            InspectorSlider("G", range: range, value: color.green) {
                onChange(color.red, $0, color.blue)
            }
            InspectorSlider("B", range: range, value: color.blue) {
                onChange(color.red, color.green, $0)
            }
        }
    }

    private var lutSection: some View {
        InspectorSection("LUT") {
            TextField("/path/to/look.cube", text: $lutPath)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 10, design: .monospaced))
            Stepper("网格 \(lutGrid)", value: $lutGrid, in: 2...64)
                .font(.system(size: 11))
            InspectorSlider("强度", range: 0...1, value: lutStrength) { lutStrength = $0 }
            HStack {
                Button("应用") {
                    applyLUT()
                }
                .buttonStyle(.borderedProminent)
                .tint(EditorPalette.accent)
                .controlSize(.small)
                Button("清除") {
                    model.setSelectedClipLUT(nil)
                }
                .controlSize(.small)
                .disabled(clip.lut == nil)
            }
            if let lut = clip.lut {
                Text(lut.path)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(EditorPalette.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            InspectorHint(".cube 只在导出/预览构建时读取，模型只保存路径和网格大小。")
        }
    }

    private func updateColor(
        exposure: Double? = nil,
        contrast: Double? = nil,
        saturation: Double? = nil,
        temperature: Double? = nil,
        tint: Double? = nil,
        lift: ColorGradeRGB? = nil,
        gamma: ColorGradeRGB? = nil,
        gain: ColorGradeRGB? = nil
    ) {
        let base = clip.color
        guard
            let color = try? ClipColorGrade(
                exposure: exposure ?? base.exposure,
                contrast: contrast ?? base.contrast,
                saturation: saturation ?? base.saturation,
                temperature: temperature ?? base.temperature,
                tint: tint ?? base.tint,
                lift: lift ?? base.lift,
                gamma: gamma ?? base.gamma,
                gain: gain ?? base.gain
            )
        else {
            model.fail("调色值超出范围。")
            return
        }
        model.setSelectedClipColor(color)
    }

    private func applyLUT() {
        do {
            let lut = try ClipLUT(
                path: lutPath,
                gridSize: lutGrid,
                strength: lutStrength
            )
            model.setSelectedClipLUT(lut)
        } catch {
            model.fail("LUT 路径为空、过长，或网格大小不在 2…64。")
        }
    }

    private func syncLUT() {
        if let lut = clip.lut {
            lutPath = lut.path
            lutGrid = lut.gridSize
            lutStrength = lut.strength
        } else {
            lutStrength = 1
        }
    }
}
