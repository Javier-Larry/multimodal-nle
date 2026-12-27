import SwiftUI
import TimelineCore

/// The real M6 render chain, shown as numbered signal stages on flat hide.
/// The engine has one linear chain, so the on-screen order is the order pixels
/// traverse: grade → LUT → key → mask.
struct EffectChainView: View {
    let clip: Clip?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            InstrumentSectionTitle(
                title: "效果链",
                detail: String(format: "ACTIVE %02d / 04", activeCount),
                eyebrow: "SIGNAL CHAIN"
            )
            VStack(spacing: 0) {
                ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                    stageCard(stage)
                    if index < stages.count - 1 {
                        stageConnector
                    }
                }
            }
        }
        .padding(10)
        .background {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
            .fill(InstrumentColor.hideBase.color)
            .overlay {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusCard,
                    style: .continuous
                )
                .strokeBorder(
                    InstrumentColor.edgeLight.color(opacity: 0.32),
                    lineWidth: 1
                )
            }
        }
    }
}

private struct SignalStage: Identifiable {
    let id: Int
    let title: String
    let detail: String
    let isActive: Bool
}

private extension EffectChainView {
    var stages: [SignalStage] {
        [
            SignalStage(
                id: 1,
                title: "调色",
                detail: gradeDetail,
                isActive: clip.map { $0.color != .identity } ?? false
            ),
            SignalStage(
                id: 2,
                title: "LUT",
                detail: lutDetail,
                isActive: clip?.lut != nil
            ),
            SignalStage(
                id: 3,
                title: "色键",
                detail: keyDetail,
                isActive: clip?.chromaKey != nil
            ),
            SignalStage(
                id: 4,
                title: "遮罩",
                detail: maskDetail,
                isActive: !(clip?.masks.isEmpty ?? true)
            )
        ]
    }

    var activeCount: Int {
        stages.filter(\.isActive).count
    }

    func stageCard(_ stage: SignalStage) -> some View {
        HStack(alignment: .center, spacing: 8) {
            stageBadge(stage)
            stageDescription(stage)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusControl,
                style: .continuous
            )
            .fill(
                stage.isActive
                    ? InstrumentColor.hideRaised.color
                    : InstrumentColor.hideDeep.color
            )
        }
        .overlay {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusControl,
                style: .continuous
            )
            .strokeBorder(
                stage.isActive
                    ? InstrumentColor.phosphor.color(opacity: 0.30)
                    : InstrumentColor.edgeLight.color(opacity: 0.28),
                lineWidth: 1
            )
        }
    }

    func stageBadge(_ stage: SignalStage) -> some View {
        Text(String(format: "%02d", stage.id))
            .font(InstrumentTypography.mono(10, weight: .semibold))
            .foregroundStyle(
                stage.isActive
                    ? InstrumentColor.phosphor.color
                    : InstrumentColor.smoke.color
            )
            .frame(width: 24, height: 24)
            .background {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusTag,
                    style: .continuous
                )
                .fill(InstrumentColor.recess.color)
            }
            .overlay {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusTag,
                    style: .continuous
                )
                .strokeBorder(
                    stage.isActive
                        ? InstrumentColor.phosphor.color(opacity: 0.45)
                        : InstrumentColor.edgeLight.color(opacity: 0.35),
                    lineWidth: 1
                )
            }
    }

    func stageDescription(_ stage: SignalStage) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            stageTitleRow(stage)
            Text(stage.detail)
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(
                    stage.isActive
                        ? InstrumentColor.linen.color
                        : InstrumentColor.smoke.color
                )
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    func stageTitleRow(_ stage: SignalStage) -> some View {
        HStack(spacing: 6) {
            Text(stage.title)
                .font(InstrumentTypography.section)
                .foregroundStyle(
                    stage.isActive
                        ? InstrumentColor.bone.color
                        : InstrumentColor.linen.color
                )
                .lineLimit(1)
            Spacer(minLength: 0)
            InstrumentLamp(
                color: InstrumentColor.phosphor,
                isOn: stage.isActive,
                size: 5
            )
            Text(stage.isActive ? "ON" : "OFF")
                .font(InstrumentTypography.mono(9, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(
                    stage.isActive
                        ? InstrumentColor.phosphor.color(opacity: 0.9)
                        : InstrumentColor.smoke.color
                )
        }
    }

    /// Thin signal rail through the stage badges. The 20pt leading offset lands
    /// on the centre of the 24pt badge inside the 8pt card padding.
    var stageConnector: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(InstrumentColor.edgeLight.color(opacity: 0.55))
                .frame(width: 1, height: 8)
                .padding(.leading, 19.5)
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }

    var gradeDetail: String {
        guard let color = clip?.color, color != .identity else { return "关闭" }
        return String(
            format: "曝光 %+.2f · 饱和 %.2f",
            color.exposure,
            color.saturation
        )
    }

    var lutDetail: String {
        clip?.lut.map { URL(fileURLWithPath: $0.path).lastPathComponent } ?? "关闭"
    }

    var keyDetail: String {
        guard let key = clip?.chromaKey else { return "关闭" }
        return String(format: "容差 %.2f · 软化 %.2f", key.tolerance, key.softness)
    }

    var maskDetail: String {
        guard let masks = clip?.masks, !masks.isEmpty else { return "关闭" }
        return "\(masks.count) 个多边形遮罩"
    }
}
