import SwiftUI

/// User-selectable app chrome accent. Reader themes keep their own accents.
enum AppAccentPreset: String, CaseIterable, Identifiable, Sendable {
    case orange
    case blue
    case green
    case purple
    case red
    case teal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .orange: return String(localized: "Orange")
        case .blue: return String(localized: "Blau")
        case .green: return String(localized: "Grün")
        case .purple: return String(localized: "Lila")
        case .red: return String(localized: "Rot")
        case .teal: return String(localized: "Petrol")
        }
    }

    /// Adaptive tint for controls / `Color.accentColor` via root `.tint`.
    /// Light variants are dark enough for tinted text on white (WCAG AA).
    var tintColor: Color {
        switch self {
        case .orange:
            return Color(light: Color(hex: "C2410C"), dark: .orange)
        case .blue:
            return Color(light: Color(hex: "1D4ED8"), dark: Color(hex: "60A5FA"))
        case .green:
            return Color(light: Color(hex: "15803D"), dark: Color(hex: "4ADE80"))
        case .purple:
            return Color(light: Color(hex: "7E22CE"), dark: Color(hex: "C084FC"))
        case .red:
            return Color(light: Color(hex: "B91C1C"), dark: Color(hex: "F87171"))
        case .teal:
            return Color(light: Color(hex: "0F766E"), dark: Color(hex: "2DD4BF"))
        }
    }

    /// Solid fill for pills/buttons with white labels (always the dark light-mode tone).
    var fillColor: Color {
        switch self {
        case .orange: return Color(hex: "C2410C")
        case .blue: return Color(hex: "1D4ED8")
        case .green: return Color(hex: "15803D")
        case .purple: return Color(hex: "7E22CE")
        case .red: return Color(hex: "B91C1C")
        case .teal: return Color(hex: "0F766E")
        }
    }

    /// Swatch shown in the settings picker (stable, appearance-independent).
    var swatchColor: Color { fillColor }

    static let `default`: AppAccentPreset = .orange

    /// Shared decode for `@AppStorage` raw strings (corrupt → Orange).
    static func resolved(storedRawValue: String) -> AppAccentPreset {
        AppAccentPreset(rawValue: storedRawValue) ?? .default
    }
}
