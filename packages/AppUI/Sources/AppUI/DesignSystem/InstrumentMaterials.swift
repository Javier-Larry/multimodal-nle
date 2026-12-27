import AppKit
import SwiftUI

/// Loads the original, generated hide tile from the AppUI resource bundle.
@MainActor
enum InstrumentTextures {
    static let hideGrain: NSImage? = loadHideGrain()

    static var hideGrainURL: URL? {
        Bundle.module.url(
            forResource: InstrumentTexture.hideGrainName,
            withExtension: InstrumentTexture.hideGrainExtension,
            subdirectory: InstrumentTexture.hideGrainSubdirectory
        ) ?? Bundle.module.url(
            forResource: InstrumentTexture.hideGrainName,
            withExtension: InstrumentTexture.hideGrainExtension
        )
    }

    private static func loadHideGrain() -> NSImage? {
        guard let url = hideGrainURL,
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.size = NSSize(
            width: InstrumentTexture.hideGrainPointSize,
            height: InstrumentTexture.hideGrainPointSize
        )
        return image
    }
}

enum InstrumentSurfaceKind {
    case desk
    case chassis
    case panel
    case raised
    case recessed
    case field
    case glass
    case monitor

    var color: InstrumentRGB {
        switch self {
        case .desk: InstrumentColor.desk
        case .chassis: InstrumentColor.hideDeep
        case .panel: InstrumentColor.hideBase
        case .raised: InstrumentColor.hideRaised
        case .recessed: InstrumentColor.recess
        case .field: InstrumentColor.hideDeep
        case .glass: InstrumentColor.glass
        case .monitor: InstrumentColor.glassDeep
        }
    }

    var acceptsGrain: Bool {
        self == .chassis || self == .panel || self == .raised
    }
}

/// A leather / glass / metal inset surface. Grain is deliberately opt-in and
/// only allowed on large static hides, never on lists, scopes or timelines.
struct InstrumentSurfaceBackground: View {
    let kind: InstrumentSurfaceKind
    var cornerRadius: CGFloat = 0
    var grain = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(kind.color.color)
            if grain && kind.acceptsGrain {
                HideGrainOverlay()
                    .clipShape(shape)
            }
            topLight(shape: shape)
            edge(shape: shape)
        }
        .compositingGroup()
    }

    @ViewBuilder
    private func topLight(shape: RoundedRectangle) -> some View {
        switch kind {
        case .desk:
            EmptyView()
        case .recessed, .field:
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.34),
                        Color.black.opacity(0.06),
                        InstrumentColor.bone.color(opacity: 0.035)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        case .glass, .monitor:
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.35), location: 0),
                        .init(color: Color.clear, location: 0.2),
                        .init(color: InstrumentColor.bone.color(opacity: 0.035), location: 0.72),
                        .init(color: Color.black.opacity(0.2), location: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .chassis, .panel, .raised:
            shape.fill(
                LinearGradient(
                    colors: [
                        InstrumentColor.bone.color(opacity: 0.045),
                        Color.clear,
                        Color.black.opacity(0.13)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    @ViewBuilder
    private func edge(shape: RoundedRectangle) -> some View {
        switch kind {
        case .desk:
            EmptyView()
        case .recessed, .field:
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.62),
                        InstrumentColor.edgeLight.color(opacity: 0.22)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: InstrumentMetric.hairline
            )
        case .glass, .monitor:
            shape.strokeBorder(InstrumentColor.bezel.color, lineWidth: 1)
                .overlay {
                    shape.strokeBorder(
                        InstrumentColor.bone.color(opacity: 0.055),
                        lineWidth: 1
                    )
                }
        case .chassis, .panel, .raised:
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        InstrumentColor.bone.color(opacity: 0.11),
                        InstrumentColor.edgeLight.color(opacity: 0.22),
                        InstrumentColor.recess.color(opacity: 0.25)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: InstrumentMetric.hairline
            )
        }
    }
}

/// Static, low-contrast repeat of the generated pores. It is an overlay, not a
/// material from AppKit, so it cannot blur or sample the video underneath.
struct HideGrainOverlay: View {
    var body: some View {
        if let image = InstrumentTextures.hideGrain {
            Image(nsImage: image)
                .resizable(resizingMode: .tile)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

enum InstrumentMetal {
    static var metalPlate: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: InstrumentColor.steelHi.color(opacity: 0.9), location: 0),
                .init(color: InstrumentColor.steel.color, location: 0.2),
                .init(color: InstrumentColor.steelLo.color, location: 0.52),
                .init(color: InstrumentColor.steel.color, location: 0.78),
                .init(color: InstrumentColor.steelHi.color(opacity: 0.72), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var metalEdge: LinearGradient {
        LinearGradient(
            colors: [
                InstrumentColor.steel.color(opacity: 0.9),
                InstrumentColor.steelLo.color,
                InstrumentColor.bezel.color
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var chromeCap: LinearGradient {
        LinearGradient(
            colors: [
                InstrumentColor.chromeHi.color,
                InstrumentColor.chrome.color,
                InstrumentColor.chromeLo.color,
                InstrumentColor.chrome.color(opacity: 0.9)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var chromeEdge: LinearGradient {
        LinearGradient(
            colors: [
                InstrumentColor.chrome.color.opacity(0.8),
                InstrumentColor.chromeLo.color.opacity(0.65),
                InstrumentColor.bezel.color
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

struct InstrumentStitchedLine: View {
    var opacity = 0.55

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let inset = InstrumentMetric.seamInset
                let lineY = InstrumentMetric.sealWidth / 2
                path.move(to: CGPoint(x: inset, y: lineY))
                path.addLine(
                    to: CGPoint(x: max(inset, proxy.size.width - inset), y: lineY)
                )
            }
            .stroke(
                InstrumentColor.seam.color(opacity: opacity),
                style: StrokeStyle(
                    lineWidth: InstrumentMetric.sealWidth,
                    lineCap: .round,
                    dash: [4, 4]
                )
            )
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Machined cold-steel label. Text on it uses the dark engraving ink with a
/// light lower edge so it reads as struck metal rather than a glowing button.
struct InstrumentMetalPlate<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var cornerRadius = InstrumentMetric.radiusControl

    init(
        cornerRadius: CGFloat = InstrumentMetric.radiusControl,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .foregroundStyle(InstrumentColor.engraveInk.color)
            .background {
                ZStack {
                    shape.fill(InstrumentMetal.metalPlate)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                InstrumentColor.bone.color(opacity: 0.22),
                                Color.clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            InstrumentColor.steelHi.color(opacity: 0.75),
                            InstrumentColor.steelDeep.color,
                            InstrumentColor.bezel.color
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            .clipShape(shape)
            .shadow(color: Color.black.opacity(0.38), radius: 2, x: 0, y: 1.5)
            .shadow(
                color: InstrumentColor.steelHi.color(opacity: 0.18),
                radius: 6,
                x: 0,
                y: -1
            )
    }
}

extension View {
    func instrumentSurface(
        _ kind: InstrumentSurfaceKind,
        cornerRadius: CGFloat = 0,
        grain: Bool = false
    ) -> some View {
        background(
            InstrumentSurfaceBackground(
                kind: kind,
                cornerRadius: cornerRadius,
                grain: grain
            )
        )
    }

    /// Recessed field shell used around native text fields. The field keeps its
    /// own text editing behaviour; only the surrounding chrome changes.
    func instrumentInputChrome(
        cornerRadius: CGFloat = InstrumentMetric.radiusControl
    ) -> some View {
        padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                InstrumentSurfaceBackground(
                    kind: .field,
                    cornerRadius: cornerRadius
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        InstrumentColor.focus.color(opacity: 0.035),
                        lineWidth: 1
                    )
            }
    }
}
