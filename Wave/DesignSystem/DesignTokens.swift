import SwiftUI

// MARK: - Design Tokens

/// Centralized design system tokens for the Wave app
/// Implements the "Liquid Vibes" glass-morphism design language by @BuildingVibes
enum DesignTokens {

    // MARK: - Spacing

    /// Consistent spacing scale for margins, padding, and gaps
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        static let xxxxl: CGFloat = 40
    }

    // MARK: - Corner Radius

    /// Rounded corner values for cards, buttons, and containers
    enum CornerRadius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
    }

    // MARK: - Shadow

    /// Elevation system for glass-morphism depth
    enum Shadow {
        case light
        case medium
        case heavy

        var color: Color {
            .black
        }

        var opacity: Double {
            switch self {
            case .light: return 0.05
            case .medium: return 0.1
            case .heavy: return 0.15
            }
        }

        var radius: CGFloat {
            switch self {
            case .light: return 8
            case .medium: return 12
            case .heavy: return 16
            }
        }

        var offset: (x: CGFloat, y: CGFloat) {
            switch self {
            case .light: return (0, 2)
            case .medium: return (0, 4)
            case .heavy: return (0, 8)
            }
        }
    }

    // MARK: - Animation

    /// Standard animation timings and curves
    enum Animation {
        /// Standard spring animation for most UI interactions
        static let spring = SwiftUI.Animation.spring(response: 0.3, dampingFraction: 0.7)

        /// Bouncy spring for playful interactions
        static let springBouncy = SwiftUI.Animation.spring(response: 0.5, dampingFraction: 0.6)

        /// Quick duration for subtle transitions
        static let quick: Double = 0.3

        /// Standard duration for most transitions
        static let standard: Double = 0.5

        /// Slow duration for dramatic effects
        static let slow: Double = 0.8
    }

    // MARK: - Typography

    /// Semantic font styles for consistent text hierarchy. All of them follow
    /// Dynamic Type; `display` stays a fixed-size hero title on purpose.
    enum Typography {
        static let display: Font = .system(size: 42, weight: .bold)
        static let headline: Font = .headline
        static let title: Font = .headline
        static let body: Font = .callout
        static let label: Font = .subheadline.weight(.medium)
        static let caption: Font = .caption
        static let smallCaption: Font = .caption2
    }

    // MARK: - Icon Sizes

    /// Standard icon sizes for consistent visual weight
    enum IconSize {
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 28
        static let xxl: CGFloat = 48
        static let xxxl: CGFloat = 56
    }

    // MARK: - Colors

    /// High-contrast adaptive color palette. App accent follows the user's
    /// preset via root `.tint` → `Color.accentColor`. Reader themes keep their own accents.
    enum Colors {
        /// Resolves to the WaveApp-selected accent **inside a tinted SwiftUI tree**.
        /// Outside SwiftUI (tests, `UIColor(…)`, snapshots) this is system orange —
        /// sample `AppAccentPreset` tint/fill colors instead.
        static let accent = Color.accentColor
        /// Decoration/gradients only — not for text. Opacity can fall below AA on light fills.
        static let accentSecondary = Color.accentColor.opacity(0.85)
        /// Label/icon color on accent fills. White stays ≥4.5:1 on preset fills.
        /// Pair with `@Environment(\.waveAccentFill)`, never a static orange fill token.
        static let onAccent = Color.white

        /// Semantic colors
        static let primary: Color = accent
        /// Opaque secondary label. Prefer over `.secondary` for body/caption text:
        /// system secondary is ~60% opacity and lands ~3.4:1 on white.
        static let textSecondary = Color(light: Color(hex: "3C3C43"), dark: Color(hex: "EBEBF5"))
        static let secondary: Color = textSecondary
        static let success: Color = .green
        /// Keep warning semantic (not tied to user accent).
        static let warning: Color = .orange
        static let error: Color = .red

        /// Adaptive backgrounds
        static let background = Color(light: .white, dark: .black)
        static let surfacePrimary = Color(light: .white, dark: Color(hex: "111111"))
        static let surfaceSecondary = Color(light: Color(hex: "F5F5F5"), dark: Color(hex: "1A1A1A"))
        static let surfaceTertiary = Color(light: Color(hex: "EBEBEB"), dark: Color(hex: "222222"))

        /// Legacy gradient support — subtle tint from the current accent
        enum Gradient {
            static let yellowOrange = LinearGradient(
                colors: [Color.accentColor.opacity(0.03), Color.accentColor.opacity(0.01)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            static let bluePurple = LinearGradient(
                colors: [Color.accentColor.opacity(0.04), Color.accentColor.opacity(0.02)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            static let greenTeal = LinearGradient(
                colors: [Color.accentColor.opacity(0.04), Color.accentColor.opacity(0.02)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            static let purpleBlue = LinearGradient(
                colors: [Color.accentColor.opacity(0.04), Color.accentColor.opacity(0.02)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    // MARK: - Liquid Glass

    enum LiquidGlass {
        static let tabBarAnimation = SwiftUI.Animation.spring(response: 0.36, dampingFraction: 0.84, blendDuration: 0.12)
        static let activeControlScale: CGFloat = 1.025
        static let inactiveControlOpacity: CGFloat = 0.86
        static let controlStateAnimation = SwiftUI.Animation.spring(response: 0.30, dampingFraction: 0.86, blendDuration: 0.10)
        static let iconSwapAnimation = SwiftUI.Animation.spring(response: 0.26, dampingFraction: 0.84, blendDuration: 0.08)
    }
}

// MARK: - Wave Background

/// Standard Wave screen background: theme-aware with subtle accent tint in dark mode
struct WaveBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var theme: ReadingTheme = .light

    var body: some View {
        ZStack {
            theme.backgroundColor
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        theme.accentColor.opacity(0.03),
                        theme.accentColor.opacity(0.01)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - App Accent Environment

extension EnvironmentValues {
    /// Solid accent fill from the user-selected `AppAccentPreset` (safe under white labels).
    @Entry var waveAccentFill: Color = AppAccentPreset.default.fillColor
}

// MARK: - View Extensions

extension View {
    /// Apply shadow from design tokens
    func shadow(_ shadow: DesignTokens.Shadow) -> some View {
        self.shadow(
            color: shadow.color.opacity(shadow.opacity),
            radius: shadow.radius,
            x: shadow.offset.x,
            y: shadow.offset.y
        )
    }

    /// Conditional view modifier
    @ViewBuilder
    func `if`<Transform: View>(_ condition: Bool, transform: (Self) -> Transform) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}
