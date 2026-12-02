import SwiftUI

// MARK: - Design System

extension View {
    /// Glass-morphism card with customizable parameters
    func glassCard(
        cornerRadius: CGFloat = DesignTokens.CornerRadius.lg,
        shadow: DesignTokens.Shadow = .light,
        padding: Bool = true
    ) -> some View {
        _ = shadow
        return self
            .if(padding) { $0.padding(DesignTokens.Spacing.lg) }
            .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: cornerRadius))
    }

    /// Error banner styling for alerts and notifications
    func errorBanner(type: BannerType = .error) -> some View {
        self
            .padding(DesignTokens.Spacing.md)
            .background {
                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md)
                    .fill(type.color.gradient)
            }
            .shadow(.light)
    }
}

enum BannerType {
    case error, warning, info, success

    var color: Color {
        switch self {
        case .error: return DesignTokens.Colors.error
        case .warning: return DesignTokens.Colors.warning
        case .info: return DesignTokens.Colors.primary
        case .success: return DesignTokens.Colors.success
        }
    }
}

// MARK: - Glass Button

struct GlassButton: View {
    enum Style {
        case primary
        case secondary
        case destructive
        case disabled

        var foregroundColor: Color {
            switch self {
            case .primary: return .white
            case .secondary: return .primary
            case .destructive: return .white
            case .disabled: return .secondary
            }
        }
    }

    let title: String
    let icon: String?
    let style: Style
    let action: () -> Void
    @Environment(\.waveAccentFill) private var waveAccentFill

    init(_ title: String, icon: String? = nil, style: Style = .primary, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.style = style
        self.action = action
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                ios26Button
            } else {
                fallbackButton
            }
        }
        .disabled(style == .disabled)
    }

    private var buttonLabel: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            if let icon {
                Image(systemName: icon)
                    .font(.callout.weight(.medium))
            }
            Text(title)
                .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, DesignTokens.Spacing.md)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private var ios26Button: some View {
        switch style {
        case .primary:
            Button(action: action) {
                buttonLabel
            }
            .buttonStyle(.glassProminent)
            .tint(waveAccentFill)
        case .secondary:
            Button(action: action) {
                buttonLabel
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.glass)
        case .destructive:
            Button(action: action) {
                buttonLabel
            }
            .buttonStyle(.glassProminent)
            .tint(DesignTokens.Colors.error)
        case .disabled:
            Button(action: action) {
                buttonLabel
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.glass)
        }
    }

    private var fallbackButton: some View {
        Button(action: action) {
            buttonLabel
                .foregroundStyle(style.foregroundColor)
                .background(fallbackButtonBackground)
        }
    }

    @ViewBuilder
    private var fallbackButtonBackground: some View {
        let shape = RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md)

        switch style {
        case .secondary:
            Color.clear
                .waveLiquidGlass(tier: .control, shape: shape)
        case .primary:
            shape.fill(waveAccentFill)
        case .destructive:
            shape.fill(DesignTokens.Colors.error)
        case .disabled:
            shape.fill(Color.gray.opacity(0.3))
        }
    }
}

// MARK: - Glass Badge

struct GlassBadge: View {
    let count: Int
    let color: Color?
    @Environment(\.waveAccentFill) private var waveAccentFill

    init(count: Int, color: Color? = nil) {
        self.count = count
        self.color = color
    }

    var body: some View {
        if count > 0 {
            Text(verbatim: "\(count)")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.white)
                .padding(.horizontal, DesignTokens.Spacing.sm)
                .padding(.vertical, DesignTokens.Spacing.xs)
                .background(color ?? waveAccentFill)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Empty State

struct EmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String?
    let actionTitle: String?
    let action: (() -> Void)?

    init(
        icon: String,
        title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xl) {
            Image(systemName: icon)
                .font(.system(size: DesignTokens.IconSize.xxl))
                .foregroundStyle(.secondary)

            VStack(spacing: DesignTokens.Spacing.sm) {
                Text(title)
                    .font(DesignTokens.Typography.headline)

                if let subtitle {
                    Text(subtitle)
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            if let actionTitle, let action {
                GlassButton(actionTitle, style: .primary, action: action)
                    .frame(maxWidth: 200)
            }
        }
        .padding(DesignTokens.Spacing.xxxl)
    }
}

struct GlassTextField: View {
    /// A resource, not a `String`: `TextField` only localizes its
    /// placeholder when it is not passed as a plain string (B-041).
    let placeholder: LocalizedStringResource
    @Binding var text: String
    let icon: String?
    let onSubmit: (() -> Void)?
    @FocusState private var isFocused: Bool

    init(_ placeholder: LocalizedStringResource, text: Binding<String>, icon: String? = nil, onSubmit: (() -> Void)? = nil) {
        self.placeholder = placeholder
        self._text = text
        self.icon = icon
        self.onSubmit = onSubmit
    }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            if let icon {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }

            // `TextField(_: LocalizedStringResource, text:)` needs iOS 26;
            // label plus prompt works back to the iOS 18.6 fallback.
            TextField(text: $text, prompt: Text(placeholder)) {
                Text(placeholder)
            }
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit {
                    onSubmit?()
                }
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, DesignTokens.Spacing.md + 2)
        .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md))
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    isFocused = false
                }
                .font(.subheadline.weight(.medium))
            }
        }
    }
}

extension Color {
    /// Creates an adaptive color that uses `light` in light mode and `dark` in dark mode
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }

    /// Returns the color as a CSS-compatible hex string (e.g. "#FF8800")
    var hexString: String {
        let uiColor = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

extension View {
    /// Sheets show the system's own glass (decided 2026-11-12, B-079): no
    /// custom background or corner radius. Kept as the single hook for all
    /// sheets in case a later SDK needs a shared adjustment.
    func waveSheetPresentationStyle() -> some View {
        self
    }
}
