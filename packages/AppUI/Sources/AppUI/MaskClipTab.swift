// swiftlint:disable function_body_length
import SwiftUI
import TimelineCore

struct MaskClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip
    @State private var editingMask: ClipMask?

    var body: some View {
        VStack(spacing: 10) {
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
        .sheet(item: $editingMask) { mask in
            MaskShapeEditor(mask: mask) { updated in
                replaceWholeMask(updated)
            }
        }
    }

    private func maskCard(_ mask: ClipMask, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(mask.editorTitle) \(index + 1)")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1)
                Spacer()
                Button("编辑形状") {
                    editingMask = mask
                }
                .controlSize(.mini)
                Button(mask.isAnimated ? "重新跟踪" : "跟踪人脸") {
                    Task { await model.trackSelectedMask(mask) }
                }
                .controlSize(.mini)
                .disabled(
                    model.isAnalyzing
                        || clip.sourceKind != .video
                        || model.assetURLs[clip.assetID] == nil
                )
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
            InspectorSlider("平滑", range: 0...1, value: mask.smoothing) { value in
                replaceMask(
                    mask,
                    feather: mask.feather,
                    inverted: mask.isInverted,
                    smoothing: value
                )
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
            .tint(InstrumentColor.mercury.color)
            if mask.isAnimated {
                HStack {
                    Text("路径关键帧 \(mask.keyframes.count)")
                        .font(InstrumentTypography.readoutSmall)
                        .foregroundStyle(InstrumentColor.linen.color)
                        .lineLimit(1)
                    Spacer()
                    Button("清除动画") {
                        model.clearSelectedMaskAnimation(mask)
                    }
                    .controlSize(.mini)
                }
            }
        }
        .padding(8)
        .instrumentSurface(.recessed, cornerRadius: InstrumentMetric.radiusControl)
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

    private func replaceWholeMask(_ mask: ClipMask) {
        guard let index = clip.masks.firstIndex(where: { $0.id == mask.id }) else {
            return
        }
        var masks = clip.masks
        masks[index] = mask
        model.setSelectedClipMasks(masks)
    }

    private func removeMask(_ mask: ClipMask) {
        model.setSelectedClipMasks(clip.masks.filter { $0.id != mask.id })
    }

    private func replaceMask(
        _ mask: ClipMask,
        feather: Double,
        inverted: Bool,
        smoothing: Double? = nil
    ) {
        guard let index = clip.masks.firstIndex(where: { $0.id == mask.id }) else {
            return
        }
        guard
            let updated = try? ClipMask(
                id: mask.id,
                points: mask.points,
                feather: feather,
                isInverted: inverted,
                smoothing: smoothing ?? mask.smoothing
            )
        else {
            return
        }
        var masks = clip.masks
        masks[index] = updated
        model.setSelectedClipMasks(masks)
    }
}

struct MaskPreset {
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

// swiftlint:enable function_body_length
