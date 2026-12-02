import SwiftUI

private struct WaveLiquidGlassModifier<S: Shape>: ViewModifier {
    let tier: LiquidGlassTier
    let shape: S
    @Environment(\.colorScheme) private var colorScheme

    /// Neutral glass highlight — white in both modes for clean, non-tinted cards
    private var highlightColor: Color {
        Color.white
    }

    /// Reduce overlay opacity in dark mode to avoid washing out OLED blacks
    private var opacityScale: Double {
        colorScheme == .dark ? 0.5 : 1.0
    }

    func body(content: Content) -> some View {
        let style = LiquidGlassStyle.style(for: tier)

        return Group {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular, in: shape)
            } else {
                content
                    .background(style.fallbackMaterial, in: shape)
            }
        }
        .overlay {
            shape
                .stroke(highlightColor.opacity(style.borderOpacity * opacityScale), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .overlay {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            highlightColor.opacity(style.topHighlightOpacity * opacityScale),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)
        }
        .overlay {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            highlightColor.opacity(style.reflectionOpacity * opacityScale),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(style.shadowPrimaryOpacity), radius: style.shadowPrimaryRadius, x: 0, y: style.shadowPrimaryYOffset)
        .shadow(color: .black.opacity(style.shadowSecondaryOpacity), radius: style.shadowSecondaryRadius, x: 0, y: style.shadowSecondaryYOffset)
    }
}

private struct WaveLiquidGlassInteractivePillModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content
                .waveLiquidGlass(tier: .emphasis, shape: Capsule())
        } else {
            content
        }
    }
}

private struct WaveGlassMorphIDModifier<ID: Hashable & Sendable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffectID(id, in: namespace)
        } else {
            content
        }
    }
}

extension View {
    func waveLiquidGlass<S: Shape>(tier: LiquidGlassTier, shape: S) -> some View {
        modifier(WaveLiquidGlassModifier(tier: tier, shape: shape))
    }

    func waveLiquidGlassInteractivePill(active: Bool) -> some View {
        modifier(WaveLiquidGlassInteractivePillModifier(active: active))
    }

    func waveGlassMorphID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        modifier(WaveGlassMorphIDModifier(id: id, namespace: namespace))
    }
}

struct WaveGlassControlCluster<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}
