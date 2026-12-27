// swiftlint:disable file_length type_body_length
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
            curveSection
            secondarySection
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
                .font(InstrumentTypography.caption.weight(.medium))
                .foregroundStyle(InstrumentColor.linen.color)
                .lineLimit(1)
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

    private var curveSection: some View {
        InspectorSection("RGB 曲线") {
            RGBCurveEditor(curves: clip.color.curves, clipID: clip.id) { curves in
                model.setSelectedClipColorCurves(curves)
            }
            InspectorHint("主曲线先映射，再映射 R/G/B 通道；分段线性。")
        }
    }

    @ViewBuilder
    private var secondarySection: some View {
        let secondary = clip.secondaryGrade
        InspectorSection("二级限定器（HSL）") {
            Toggle(
                "启用限定器",
                isOn: Binding(
                    get: { secondary != nil },
                    set: { enabled in
                        if enabled {
                            applySecondary(
                                hueCenter: 0.08,
                                hueWidth: 0.12,
                                softness: 0.05,
                                saturationLow: 0,
                                saturationHigh: 1,
                                luminanceLow: 0,
                                luminanceHigh: 1,
                                invert: false,
                                exposure: 0.5,
                                saturation: 1
                            )
                        } else {
                            model.setSelectedClipSecondaryGrade(nil)
                        }
                    }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(InstrumentColor.mercury.color)
            if let secondary {
                InspectorSlider(
                    "色相中心",
                    range: 0...1,
                    value: secondary.hueCenter
                ) { value in
                    updateSecondary(secondary) { $0.hueCenter = value }
                }
                InspectorSlider(
                    "色相宽度",
                    range: 0...0.5,
                    value: secondary.hueWidth
                ) { value in
                    updateSecondary(secondary) { $0.hueWidth = value }
                }
                InspectorSlider(
                    "羽化",
                    range: 0...0.25,
                    value: secondary.softness
                ) { value in
                    updateSecondary(secondary) { $0.softness = value }
                }
                InspectorSlider(
                    "饱和度下限",
                    range: 0...1,
                    value: secondary.saturationLow
                ) { value in
                    updateSecondary(secondary) { $0.saturationLow = min(value, $0.saturationHigh) }
                }
                InspectorSlider(
                    "饱和度上限",
                    range: 0...1,
                    value: secondary.saturationHigh
                ) { value in
                    updateSecondary(secondary) { $0.saturationHigh = max(value, $0.saturationLow) }
                }
                InspectorSlider(
                    "亮度下限",
                    range: 0...1,
                    value: secondary.luminanceLow
                ) { value in
                    updateSecondary(secondary) { $0.luminanceLow = min(value, $0.luminanceHigh) }
                }
                InspectorSlider(
                    "亮度上限",
                    range: 0...1,
                    value: secondary.luminanceHigh
                ) { value in
                    updateSecondary(secondary) { $0.luminanceHigh = max(value, $0.luminanceLow) }
                }
                Toggle(
                    "反选",
                    isOn: Binding(
                        get: { secondary.invert },
                        set: { value in
                            updateSecondary(secondary) { $0.invert = value }
                        }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(InstrumentColor.mercury.color)
                InspectorSlider(
                    "二级曝光",
                    range: -2...2,
                    value: secondary.grade.exposure
                ) { value in
                    updateSecondary(secondary) { $0.exposure = value }
                }
                InspectorSlider(
                    "二级饱和度",
                    range: 0...2,
                    value: secondary.grade.saturation
                ) { value in
                    updateSecondary(secondary) { $0.saturation = value }
                }
                InspectorHint("按调色前颜色筛选；只有命中的区域应用二级曝光/饱和度。")
            } else {
                InspectorHint("用 HSL 色相/饱和度/亮度圈定区域，再单独调色（如天空、肤色）。")
            }
        }
    }

    private struct SecondaryDraft {
        var hueCenter: Double
        var hueWidth: Double
        var softness: Double
        var saturationLow: Double
        var saturationHigh: Double
        var luminanceLow: Double
        var luminanceHigh: Double
        var invert: Bool
        var exposure: Double
        var saturation: Double

        init(_ secondary: ClipSecondaryGrade) {
            hueCenter = secondary.hueCenter
            hueWidth = secondary.hueWidth
            softness = secondary.softness
            saturationLow = secondary.saturationLow
            saturationHigh = secondary.saturationHigh
            luminanceLow = secondary.luminanceLow
            luminanceHigh = secondary.luminanceHigh
            invert = secondary.invert
            exposure = secondary.grade.exposure
            saturation = secondary.grade.saturation
        }
    }

    private func updateSecondary(
        _ secondary: ClipSecondaryGrade,
        _ change: (inout SecondaryDraft) -> Void
    ) {
        var draft = SecondaryDraft(secondary)
        change(&draft)
        applySecondary(
            hueCenter: draft.hueCenter,
            hueWidth: draft.hueWidth,
            softness: draft.softness,
            saturationLow: draft.saturationLow,
            saturationHigh: draft.saturationHigh,
            luminanceLow: draft.luminanceLow,
            luminanceHigh: draft.luminanceHigh,
            invert: draft.invert,
            exposure: draft.exposure,
            saturation: draft.saturation,
            contrast: secondary.grade.contrast,
            temperature: secondary.grade.temperature,
            tint: secondary.grade.tint,
            lift: secondary.grade.lift,
            gamma: secondary.grade.gamma,
            gain: secondary.grade.gain
        )
    }

    // swiftlint:disable:next function_parameter_count
    private func applySecondary(
        hueCenter: Double,
        hueWidth: Double,
        softness: Double,
        saturationLow: Double,
        saturationHigh: Double,
        luminanceLow: Double,
        luminanceHigh: Double,
        invert: Bool,
        exposure: Double,
        saturation: Double,
        contrast: Double = 0,
        temperature: Double = 0,
        tint: Double = 0,
        lift: ColorGradeRGB = .zero,
        gamma: ColorGradeRGB = .one,
        gain: ColorGradeRGB = .one
    ) {
        do {
            let grade = try ClipColorGrade(
                exposure: exposure,
                contrast: contrast,
                saturation: saturation,
                temperature: temperature,
                tint: tint,
                lift: lift,
                gamma: gamma,
                gain: gain
            )
            let secondary = try ClipSecondaryGrade(
                hueCenter: hueCenter,
                hueWidth: hueWidth,
                softness: softness,
                saturationLow: saturationLow,
                saturationHigh: saturationHigh,
                luminanceLow: luminanceLow,
                luminanceHigh: luminanceHigh,
                invert: invert,
                grade: grade
            )
            model.setSelectedClipSecondaryGrade(secondary)
        } catch {
            model.fail("二级限定器参数超出范围。")
        }
    }

    private var lutSection: some View {
        InspectorSection("LUT") {
            TextField("/path/to/look.cube", text: $lutPath)
                .textFieldStyle(.plain)
                .font(InstrumentTypography.mono(11, weight: .regular))
                .foregroundStyle(InstrumentColor.bone.color)
                .instrumentInputChrome()
            Stepper("网格 \(lutGrid)", value: $lutGrid, in: 2...64)
                .font(InstrumentTypography.caption)
            InspectorSlider("强度", range: 0...1, value: lutStrength) { lutStrength = $0 }
            HStack {
                Button("应用") {
                    applyLUT()
                }
                .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
                Button("清除") {
                    model.setSelectedClipLUT(nil)
                }
                .controlSize(.small)
                .disabled(clip.lut == nil)
            }
            if let lut = clip.lut {
                Text(lut.path)
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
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

// swiftlint:enable file_length type_body_length
