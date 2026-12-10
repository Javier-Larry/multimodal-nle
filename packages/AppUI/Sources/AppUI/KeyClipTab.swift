import SwiftUI
import TimelineCore

struct KeyClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var tolerance = 0.2
    @State private var softness = 0.1
    @State private var spill = 0.5
    @State private var useBlue = false

    var body: some View {
        VStack(spacing: 10) {
            chromaSection
            masksSection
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

            if clip.chromaKey != nil {
                Picker("幕布颜色", selection: $useBlue) {
                    Text("绿幕").tag(false)
                    Text("蓝幕").tag(true)
                }
                .pickerStyle(.segmented)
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
                InspectorHint("在 Cb/Cr 平面计算色度距离，亮度变化不影响键控。")
            } else {
                InspectorHint("打开后对整段画面做色度键；复杂背景请配合遮罩收边。")
            }
        }
    }

    private var masksSection: some View {
        InspectorSection("遮罩") {
            ForEach(Array(clip.masks.enumerated()), id: \.element.id) { index, mask in
                maskCard(mask, index: index)
            }
            if clip.masks.isEmpty {
                InspectorHint("多个遮罩相乘（交集）。羽化按归一化宽度计算。")
            }
            HStack(spacing: 6) {
                ForEach(MaskPreset.all, id: \.title) { preset in
                    Button(preset.title) {
                        addMask(preset)
                    }
                    .controlSize(.small)
                    .disabled(clip.masks.count >= 16)
                }
                Spacer()
            }
        }
    }

    private func maskCard(_ mask: ClipMask, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(mask.editorTitle) \(index + 1)")
                    .font(.system(size: 11, weight: .medium))
                Spacer()
                Button(role: .destructive) {
                    removeMask(mask)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
            InspectorSlider("羽化", range: 0...0.5, value: mask.feather) { value in
                replaceMask(mask, feather: value, inverted: mask.isInverted)
            }
            Toggle(
                "反转",
                isOn: Binding(
                    get: { mask.isInverted },
                    set: { replaceMask(mask, feather: mask.feather, inverted: $0) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.black.opacity(0.18))
        )
    }

    private func applyKey() {
        let color = useBlue ? ClipColorRGB.blue : ClipColorRGB.green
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

    private func addMask(_ preset: MaskPreset) {
        guard
            clip.masks.count < 16,
            let mask = try? ClipMask(
                points: preset.points.map { try MaskPoint(x: $0.0, y: $0.1) }
            )
        else {
            return
        }
        model.setSelectedClipMasks(clip.masks + [mask])
    }

    private func removeMask(_ mask: ClipMask) {
        model.setSelectedClipMasks(clip.masks.filter { $0.id != mask.id })
    }

    private func replaceMask(
        _ mask: ClipMask,
        feather: Double,
        inverted: Bool
    ) {
        guard let index = clip.masks.firstIndex(where: { $0.id == mask.id }) else {
            return
        }
        guard
            let updated = try? ClipMask(
                id: mask.id,
                points: mask.points,
                feather: feather,
                isInverted: inverted
            )
        else {
            return
        }
        var masks = clip.masks
        masks[index] = updated
        model.setSelectedClipMasks(masks)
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

private struct MaskPreset {
    let title: String
    let points: [(Double, Double)]

    static let all: [MaskPreset] = [
        MaskPreset(
            title: "矩形",
            points: [(0.12, 0.14), (0.88, 0.14), (0.88, 0.86), (0.12, 0.86)]
        ),
        MaskPreset(
            title: "三角形",
            points: [(0.5, 0.12), (0.88, 0.84), (0.12, 0.84)]
        ),
        MaskPreset(title: "椭圆", points: ellipsePoints())
    ]

    private static func ellipsePoints() -> [(Double, Double)] {
        (0..<12).map { index in
            let angle = Double(index) / 12 * 2 * Double.pi
            return (0.5 + cos(angle) * 0.34, 0.5 + sin(angle) * 0.26)
        }
    }
}
