import SwiftUI

/// Reading theme for the Reader View, providing colors and CSS for article rendering
enum ReadingTheme: String, CaseIterable, Codable {
    case light
    case dark
    case sepia
    case forest
    case ocean
    case paper

    static let defaultTheme: ReadingTheme = .light

    // MARK: - Display

    var displayName: String {
        switch self {
        case .light:  String(localized: "Hell")
        case .dark:   String(localized: "Dunkel")
        case .sepia:  String(localized: "Sepia")
        case .forest: String(localized: "Wald")
        case .ocean:  String(localized: "Ozean")
        case .paper:  String(localized: "Papier")
        }
    }

    var icon: String {
        switch self {
        case .light:  "sun.max"
        case .dark:   "moon"
        case .sepia:  "book"
        case .forest: "leaf"
        case .ocean:  "water.waves"
        case .paper:  "doc.plaintext"
        }
    }

    /// Whether the theme uses a dark background
    var isDark: Bool {
        switch self {
        case .dark, .forest, .ocean: true
        default: false
        }
    }

    // MARK: - Color Tokens

    var backgroundColor: Color {
        switch self {
        case .light:  Color(hex: "FFFFFF")
        case .dark:   Color(hex: "1A1A1A")
        case .sepia:  Color(hex: "F4ECD8")
        case .forest: Color(hex: "1E2A1E")
        case .ocean:  Color(hex: "1A2332")
        case .paper:  Color(hex: "FAF6F1")
        }
    }

    var textColor: Color {
        switch self {
        case .light:  Color(hex: "1A1A1A")
        case .dark:   Color(hex: "E5E5E5")
        case .sepia:  Color(hex: "4A3728")
        case .forest: Color(hex: "D4DDD4")
        case .ocean:  Color(hex: "CBD5E1")
        case .paper:  Color(hex: "2C2C2C")
        }
    }

    /// Meta / captions. Tuned for ≥4.5:1 on `backgroundColor` and on the
    /// AI-summary card fill (`codeBackground` at 50% over the theme bg).
    var secondaryTextColor: Color {
        switch self {
        case .light:  Color(hex: "6B7280")
        case .dark:   Color(hex: "9CA3AF")
        case .sepia:  Color(hex: "5C5045")
        case .forest: Color(hex: "8FAF8F")
        case .ocean:  Color(hex: "8FA3B5")
        case .paper:  Color(hex: "6B6B6B")
        }
    }

    /// Icons and accent text. Light themes use a darker orange/terracotta so
    /// accent-as-text still clears WCAG AA on white / cream backgrounds.
    var accentColor: Color {
        switch self {
        case .light:  Color(hex: "C2410C")
        case .dark:   Color.orange
        case .sepia:  Color(hex: "6B5010") // warm brown-gold; distinct from link
        case .forest: Color(hex: "4CAF50")
        case .ocean:  Color(hex: "4A9EE5")
        case .paper:  Color(hex: "A34B32")
        }
    }

    /// In-article links. Light / sepia / paper darkened vs system blues/browns
    /// that sat just under 4.5:1 on the theme background.
    var linkColor: Color {
        switch self {
        case .light:  Color(hex: "0066D6")
        case .dark:   Color(hex: "5AC8FA")
        case .sepia:  Color(hex: "405A72") // cool slate-blue vs warm accent
        case .forest: Color(hex: "66BB6A")
        case .ocean:  Color(hex: "64B5F6")
        case .paper:  Color(hex: "9A4428")
        }
    }

    var codeBackground: Color {
        switch self {
        case .light:  Color(hex: "F5F5F5")
        case .dark:   Color(hex: "2A2A2A")
        case .sepia:  Color(hex: "E8DFC9")
        case .forest: Color(hex: "2A3A2A")
        case .ocean:  Color(hex: "243447")
        case .paper:  Color(hex: "EFEBE5")
        }
    }

    var blockquoteBorder: Color {
        switch self {
        case .light:  Color(hex: "D1D5DB")
        case .dark:   Color(hex: "4B5563")
        case .sepia:  Color(hex: "C4B5A0")
        case .forest: Color(hex: "4A6B4A")
        case .ocean:  Color(hex: "3D5A80")
        case .paper:  Color(hex: "C8BFB0")
        }
    }

    var dividerColor: Color {
        switch self {
        case .light:  Color(hex: "E5E7EB")
        case .dark:   Color(hex: "374151")
        case .sepia:  Color(hex: "D4C5A9")
        case .forest: Color(hex: "3A5A3A")
        case .ocean:  Color(hex: "2D4A6A")
        case .paper:  Color(hex: "D8D0C4")
        }
    }

    // MARK: - CSS Generation

    /// CSS :root block with theme color variables for WKWebView rendering
    var cssVariables: String {
        """
        :root {
            --bg-color: \(Self.colorToHex(backgroundColor));
            --text-color: \(Self.colorToHex(textColor));
            --secondary-text-color: \(Self.colorToHex(secondaryTextColor));
            --accent-color: \(Self.colorToHex(accentColor));
            --link-color: \(Self.colorToHex(linkColor));
            --code-bg: \(Self.colorToHex(codeBackground));
            --blockquote-border: \(Self.colorToHex(blockquoteBorder));
            --divider-color: \(Self.colorToHex(dividerColor));
        }
        """
    }

    /// Converts a SwiftUI Color to a CSS hex string (e.g. "#FF5500")
    private static func colorToHex(_ color: Color) -> String {
        let uiColor = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}
