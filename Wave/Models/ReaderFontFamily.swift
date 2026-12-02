import SwiftUI
import UIKit

enum ReaderFontFamily: String, CaseIterable, Codable {
    case sfPro
    case newYork
    case georgia
    case palatino
    case sfMono

    static let defaultFont: ReaderFontFamily = .sfPro

    var displayName: String {
        switch self {
        case .sfPro:    return "SF Pro"
        case .newYork:  return "New York"
        case .georgia:  return "Georgia"
        case .palatino: return "Palatino"
        case .sfMono:   return "SF Mono"
        }
    }

    var sampleText: String {
        "The quick brown fox jumps over the lazy dog."
    }

    /// Scales a design-time point size with Dynamic Type.
    /// Use for Reader CSS/`WKWebView`, spacing, and raw `CGFloat`s that must track text.
    /// Pass `compatibleWith` in tests to pin an explicit content-size category.
    static func scaledPointSize(
        _ size: CGFloat,
        textStyle: UIFont.TextStyle = .body,
        compatibleWith traitCollection: UITraitCollection? = nil
    ) -> CGFloat {
        let metrics = UIFontMetrics(forTextStyle: textStyle)
        if let traitCollection {
            return metrics.scaledValue(for: size, compatibleWith: traitCollection)
        }
        return metrics.scaledValue(for: size)
    }

    // MARK: - Chrome (design size × UIFontMetrics, text style picked by size)

    /// Chrome font at an explicit Dynamic Type size. Views use `chromeFont(_:size:weight:)`,
    /// which passes the size from the environment so text updates with the setting.
    func chromeUIFont(size: CGFloat, weight: Font.Weight, dynamicTypeSize: DynamicTypeSize) -> UIFont {
        scaledDesignUIFont(
            size: size,
            weight: weight,
            textStyle: Self.textStyle(forDesignSize: size),
            compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        )
    }

    static func textStyle(forDesignSize size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<12: .caption2
        case ..<13: .caption
        case ..<14: .footnote
        case ..<16: .subheadline
        case ..<17: .callout
        case ..<18: .body
        case ..<22: .title3
        case ..<24: .title2
        case ..<30: .title
        default: .largeTitle
        }
    }

    // MARK: - Reader (design size × UIFontMetrics)

    /// Reader body — `size` is the design size at the default content-size category;
    /// Dynamic Type scales from there so the Reader slider and system setting compose.
    func scaledBodyFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        relativeTo textStyle: Font.TextStyle = .body
    ) -> Font {
        Font(scaledDesignUIFont(size: size, weight: weight, textStyle: textStyle))
    }

    /// Reader headings — same composition as body, relative to a title style by default.
    func scaledHeadingFont(
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle = .title2
    ) -> Font {
        Font(scaledDesignUIFont(size: size, weight: .bold, textStyle: textStyle))
    }

    /// CSS font-family value for WKWebView fallback blocks
    var cssFontFamily: String {
        switch self {
        case .sfPro:    return "-apple-system, 'SF Pro Text', system-ui, sans-serif"
        case .newYork:  return "'New York', 'Iowan Old Style', Georgia, serif"
        case .georgia:  return "Georgia, 'Times New Roman', serif"
        case .palatino: return "Palatino, 'Palatino Linotype', 'Book Antiqua', serif"
        case .sfMono:   return "'SF Mono', Menlo, Consolas, monospace"
        }
    }

    // MARK: - UIFont helpers (chrome / Reader / tests)

    /// Unscaled design `UIFont` — chrome helpers and tests that assert category independence.
    func designUIFont(size: CGFloat, weight: Font.Weight = .regular) -> UIFont {
        baseUIFont(size: size, weight: weight)
    }

    /// Dynamic-Type-scaled design `UIFont`. Pass `compatibleWith` to pin a trait collection in tests.
    func scaledDesignUIFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        textStyle: Font.TextStyle = .body,
        compatibleWith traitCollection: UITraitCollection? = nil
    ) -> UIFont {
        let uiStyle = textStyle.waveUIFontTextStyle
        let metrics = UIFontMetrics(forTextStyle: uiStyle)
        let base = baseUIFont(size: size, weight: weight)
        if let traitCollection {
            return metrics.scaledFont(for: base, compatibleWith: traitCollection)
        }
        return metrics.scaledFont(for: base)
    }

    // MARK: - Private

    private func baseUIFont(size: CGFloat, weight: Font.Weight) -> UIFont {
        let uiWeight = weight.waveUIFontWeight
        switch self {
        case .sfPro:
            return UIFont.systemFont(ofSize: size, weight: uiWeight)
        case .newYork:
            let base = UIFont.systemFont(ofSize: size, weight: uiWeight)
            if let descriptor = base.fontDescriptor.withDesign(.serif) {
                return UIFont(descriptor: descriptor, size: size)
            }
            return base
        case .georgia:
            // Georgia ships only Regular + Bold; weights below semibold collapse
            // to Regular, semibold and above to Bold.
            let name = uiWeight >= .semibold ? "Georgia-Bold" : "Georgia"
            return UIFont(name: name, size: size)
                ?? UIFont.systemFont(ofSize: size, weight: uiWeight)
        case .palatino:
            // Palatino likewise only exposes Regular + Bold faces; intermediate
            // weights collapse the same way as Georgia.
            let name = uiWeight >= .semibold ? "Palatino-Bold" : "Palatino"
            return UIFont(name: name, size: size)
                ?? UIFont.systemFont(ofSize: size, weight: uiWeight)
        case .sfMono:
            let base = UIFont.systemFont(ofSize: size, weight: uiWeight)
            if let descriptor = base.fontDescriptor.withDesign(.monospaced) {
                return UIFont(descriptor: descriptor, size: size)
            }
            return base
        }
    }
}

private extension Font.TextStyle {
    var waveUIFontTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .body: return .body
        case .callout: return .callout
        case .subheadline: return .subheadline
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        @unknown default: return .body
        }
    }
}

private extension Font.Weight {
    var waveUIFontWeight: UIFont.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }
}

// MARK: - Chrome font modifier

extension View {
    /// App chrome text in the reader's font family. Follows Dynamic Type from
    /// the closest text style, including `dynamicTypeSize` limits.
    func chromeFont(_ family: ReaderFontFamily, size: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(ChromeFontModifier(family: family, size: size, weight: weight))
    }
}

private struct ChromeFontModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let family: ReaderFontFamily
    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content.font(Font(family.chromeUIFont(size: size, weight: weight, dynamicTypeSize: dynamicTypeSize)))
    }
}
