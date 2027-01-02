import SwiftUI
import TimelineCore

extension ClipEffect.Kind {
    var displayName: String {
        switch self {
        case .blur:
            "模糊"
        case .sharpen:
            "锐化"
        case .glow:
            "辉光"
        case .vignette:
            "暗角"
        case .grain:
            "胶片颗粒"
        case .pixelate:
            "像素化"
        case .halftone:
            "半色调"
        case .edgeDetect:
            "边缘检测"
        case .chromaticAberration:
            "色散"
        }
    }

    var iconName: String {
        switch self {
        case .blur:
            "drop.circle"
        case .sharpen:
            "wand.and.rays"
        case .glow:
            "sun.max"
        case .vignette:
            "circle.dotted"
        case .grain:
            "squareshape.split.3x3"
        case .pixelate:
            "square.grid.3x3"
        case .halftone:
            "circle.grid.3x3"
        case .edgeDetect:
            "square.dashed"
        case .chromaticAberration:
            "circle.lefthalf.filled"
        }
    }

    var defaultAmount: Double {
        switch self {
        case .blur:
            6
        case .sharpen:
            0.6
        case .glow:
            8
        case .vignette:
            0.35
        case .grain:
            0.15
        case .pixelate:
            8
        case .halftone:
            8
        case .edgeDetect:
            0.5
        case .chromaticAberration:
            3
        }
    }

    var amountLabel: String {
        switch self {
        case .blur:
            "半径"
        case .sharpen:
            "强度"
        case .glow:
            "半径"
        case .vignette:
            "强度"
        case .grain:
            "强度"
        case .pixelate:
            "像素块"
        case .halftone:
            "网格"
        case .edgeDetect:
            "强度"
        case .chromaticAberration:
            "偏移"
        }
    }
}

/// Human surface for the same per-clip effect chain the `set_clip_effects`
/// tool edits. Each drag commits through the L1 setter and undo stack.
struct EffectsClipTab: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    var body: some View {
        VStack(spacing: 10) {
            InspectorSection("效果链") {
                HStack(spacing: 8) {
                    Text(clip.effects.isEmpty ? "还没有效果" : "已添加 \(clip.effects.count) / 16")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                    Spacer(minLength: 8)
                    Menu {
                        ForEach(ClipEffect.Kind.allCases, id: \.self) { kind in
                            Button {
                                add(kind)
                            } label: {
                                Label(kind.displayName, systemImage: kind.iconName)
                            }
                        }
                    } label: {
                        Label("添加效果", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(clip.effects.count >= 16)
                    .help(clip.effects.count >= 16 ? "每个片段最多 16 个效果" : "向效果链追加效果")
                }
            }
            ForEach(clip.effects) { effect in
                effectCard(effect)
            }
        }
    }

    // swiftlint:disable:next function_body_length
    private func effectCard(_ effect: ClipEffect) -> some View {
        InspectorSection(effect.kind.displayName) {
            HStack(spacing: 6) {
                Text(effect.kind.amountLabel)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                Spacer(minLength: 6)
                if let index = clip.effects.firstIndex(where: { $0.id == effect.id }) {
                    Button {
                        move(index, by: -1)
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == 0)
                    .help("上移")
                    Button {
                        move(index, by: 1)
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index >= clip.effects.count - 1)
                    .help("下移")
                    Button(role: .destructive) {
                        remove(effect.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("移除效果")
                }
            }
            InspectorSlider(
                effect.kind.amountLabel,
                range: effect.kind.amountRange,
                value: effect.amount,
                format: { value in
                    let digits = effect.kind == .pixelate || effect.kind == .halftone
                        ? "%.0f"
                        : "%.2f"
                    return String(format: digits, value)
                },
                onCommit: { value in replace(effect, amount: value) }
            )
            if effect.kind == .glow {
                InspectorSlider(
                    "发光强度",
                    range: 0...4,
                    value: effect.intensity
                ) { value in
                    replace(effect, intensity: value)
                }
            }
            if effect.kind == .halftone {
                InspectorSlider(
                    "网角",
                    range: 0...180,
                    value: effect.angle,
                    format: { String(format: "%.0f°", $0) },
                    onCommit: { value in replace(effect, angle: value) }
                )
            }
            if effect.kind == .grain {
                Stepper(
                    "随机种子 \(effect.seed)",
                    value: Binding(
                        get: { effect.seed },
                        set: { value in replace(effect, seed: value) }
                    ),
                    in: 0...100_000
                )
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
                .controlSize(.small)
            }
        }
    }

    private func add(_ kind: ClipEffect.Kind) {
        guard clip.effects.count < 16,
              let effect = try? ClipEffect(kind: kind, amount: kind.defaultAmount)
        else {
            return
        }
        model.setSelectedClipEffects(clip.effects + [effect])
    }

    private func remove(_ id: UUID) {
        model.setSelectedClipEffects(clip.effects.filter { $0.id != id })
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard clip.effects.indices.contains(index),
              clip.effects.indices.contains(target)
        else {
            return
        }
        var reordered = clip.effects
        reordered.swapAt(index, target)
        model.setSelectedClipEffects(reordered)
    }

    private func replace(
        _ effect: ClipEffect,
        amount: Double? = nil,
        intensity: Double? = nil,
        angle: Double? = nil,
        seed: Int? = nil
    ) {
        guard let updated = try? ClipEffect(
            id: effect.id,
            kind: effect.kind,
            amount: amount ?? effect.amount,
            intensity: intensity ?? effect.intensity,
            angle: angle ?? effect.angle,
            seed: seed ?? effect.seed
        ) else {
            return
        }
        model.setSelectedClipEffects(
            clip.effects.map { $0.id == effect.id ? updated : $0 }
        )
    }
}
