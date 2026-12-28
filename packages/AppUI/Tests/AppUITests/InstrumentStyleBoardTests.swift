import AppKit
import SwiftUI
import Testing
@testable import AppUI

@MainActor
@Suite("Instrument style board")
struct InstrumentStyleBoardTests {
    private struct Swatch {
        let name: String
        let rgb: InstrumentRGB
    }

    private let swatches: [Swatch] = [
        Swatch(name: "hide deep", rgb: InstrumentColor.hideDeep),
        Swatch(name: "hide base", rgb: InstrumentColor.hideBase),
        Swatch(name: "hide raised", rgb: InstrumentColor.hideRaised),
        Swatch(name: "steel", rgb: InstrumentColor.steel),
        Swatch(name: "chrome", rgb: InstrumentColor.chrome),
        Swatch(name: "bone", rgb: InstrumentColor.bone),
        Swatch(name: "linen", rgb: InstrumentColor.linen),
        Swatch(name: "smoke", rgb: InstrumentColor.smoke),
        Swatch(name: "action", rgb: InstrumentColor.action),
        Swatch(name: "ice", rgb: InstrumentColor.signal),
        Swatch(name: "frost", rgb: InstrumentColor.focus),
        Swatch(name: "glass", rgb: InstrumentColor.glassDeep)
    ]

    @Test("real material tokens, type and orb form one reviewable style frame")
    func styleBoard() throws {
        let board = ZStack {
            InstrumentSurfaceBackground(
                kind: .chassis,
                cornerRadius: 22,
                grain: true
            )
            VStack(alignment: .leading, spacing: 20) {
                header
                HStack(alignment: .center, spacing: 30) {
                    AgentOrbAperture(activity: .idle, orbSize: 140)
                    VStack(alignment: .leading, spacing: 16) {
                        Text("黑色机壳退到暗处，钢与冰白只给功能件，\n镂空棱体只留灰阶，提问时才亮起青蓝。")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(InstrumentColor.bone.color)
                            .lineSpacing(3)
                        Text("GRAPHITE / STEEL / WHITE LIGHT")
                            .font(InstrumentTypography.mono(10, weight: .semibold))
                            .tracking(1.8)
                            .foregroundStyle(InstrumentColor.signal.color(opacity: 0.8))
                        swatchGrid
                        actionRow
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
                footerNote
            }
            .padding(28)
        }
        .frame(width: 1000, height: 620)
        .environment(\.agentOrbRenderMode, .still)
        let renderer = ImageRenderer(
            content: board.environment(\.colorScheme, .dark)
        )
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let data = try #require(
            NSBitmapImageRep(cgImage: image).representation(
                using: .png,
                properties: [:]
            )
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("nucleus-style-board.png")
        try data.write(to: url)
        print("style board: \(url.path)")
        #expect(data.count > 80_000)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            AgentOrbMark(size: 28, tint: InstrumentColor.signal.color)
            VStack(alignment: .leading, spacing: 2) {
                Text("NUCLEUS / INSTRUMENT")
                    .font(InstrumentTypography.mono(11, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("Multimodal NLE · material study 01")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            Spacer()
            InstrumentLamp(color: InstrumentColor.signal, isOn: true)
            Text("DEEPSEEK AGENT READY")
                .font(InstrumentTypography.mono(9, weight: .medium))
                .tracking(1.2)
                .foregroundStyle(InstrumentColor.linen.color)
        }
    }

    private var swatchGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(118), spacing: 8), count: 4),
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(swatches, id: \.name) { swatch in
                VStack(alignment: .leading, spacing: 5) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(swatch.rgb.color)
                        .frame(height: 34)
                        .overlay {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(
                                    InstrumentColor.bone.color(opacity: 0.1),
                                    lineWidth: 1
                                )
                        }
                    Text(swatch.name)
                        .font(InstrumentTypography.mono(9, weight: .medium))
                        .foregroundStyle(InstrumentColor.linen.color)
                    Text(swatch.rgb.hex)
                        .font(InstrumentTypography.mono(8, weight: .regular))
                        .foregroundStyle(InstrumentColor.smoke.color)
                }
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button("导出成片") {}
                .buttonStyle(InstrumentPrimaryButtonStyle())
            Button("仅预览") {}
                .buttonStyle(InstrumentSecondaryButtonStyle())
            Button("撤销") {}
                .buttonStyle(InstrumentQuietButtonStyle())
            TextField("说说想剪什么…", text: .constant(""))
                .textFieldStyle(.plain)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .frame(width: 156)
                .instrumentInputChrome()
        }
    }

    private var footerNote: some View {
        HStack(spacing: 10) {
            InstrumentStitchedLine(opacity: 0.4)
                .frame(maxWidth: 180)
            Text("材质只做机壳与边件；动态、留白和操作件保持现代 NLE 的效率。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
            Spacer()
            InstrumentTag(
                title: "主动作 = 深墨 / 冰白",
                tint: InstrumentColor.action,
                icon: "sun.max"
            )
        }
    }
}
