import Testing
import Foundation
import SwiftUI
import UIKit
@testable import Wave

struct ReadingThemeTests {

    @Test func allThemesHaveUniqueNames() {
        let names = ReadingTheme.allCases.map(\.displayName)
        #expect(names.count == Set(names).count)
    }

    @Test func allThemesProvideAllColors() {
        for theme in ReadingTheme.allCases {
            _ = theme.backgroundColor
            _ = theme.textColor
            _ = theme.accentColor
            _ = theme.linkColor
            _ = theme.codeBackground
        }
    }

    @Test func themeCount() {
        #expect(ReadingTheme.allCases.count == 6)
    }

    /// WCAG 2.1 AA: body/meta/link/accent text ≥4.5:1 on theme background and
    /// on the AI-summary card fill (codeBackground at 50% over the theme bg).
    @Test func themeTextMeetsContrastOnBackgroundAndSummaryCard() {
        for theme in ReadingTheme.allCases {
            let style: UIUserInterfaceStyle = theme.isDark ? .dark : .light
            let bg = uiRGB(theme.backgroundColor, style: style)
            let card = alphaBlend(uiRGB(theme.codeBackground, style: style), alpha: 0.5, over: bg)
            for (name, color) in [
                ("text", theme.textColor),
                ("secondary", theme.secondaryTextColor),
                ("link", theme.linkColor),
                ("accent", theme.accentColor)
            ] {
                let fg = uiRGB(color, style: style)
                let onBg = contrastRatio(fg, bg)
                let onCard = contrastRatio(fg, card)
                #expect(onBg >= 4.5, "\(theme).\(name) on background")
                #expect(onCard >= 4.5, "\(theme).\(name) on summary card")
            }
        }
    }

    /// Teilen pill: white `onAccent` on every preset `fillColor` ≥4.5:1.
    @Test func sharePillOnAccentMeetsContrastOnAccentFill() {
        for preset in AppAccentPreset.allCases {
            for style: UIUserInterfaceStyle in [.light, .dark] {
                let label = uiRGB(DesignTokens.Colors.onAccent, style: style)
                let fill = uiRGB(preset.fillColor, style: style)
                let ratio = contrastRatio(label, fill)
                #expect(ratio >= 4.5)
            }
        }
    }

    /// Chrome tokens: every preset tint/fill clears AA; opaque secondary still clears on chrome bg.
    /// Do not sample `DesignTokens.Colors.accent` here — outside a tinted view tree it is system orange.
    @Test func chromeAccentAndTextSecondaryMeetContrast() {
        let cases: [(UIUserInterfaceStyle, RGB)] = [
            (.light, RGB(r: 1, g: 1, b: 1)),
            (.dark, RGB(r: 0, g: 0, b: 0))
        ]
        for (style, bg) in cases {
            let secondary = uiRGB(DesignTokens.Colors.textSecondary, style: style)
            let secondaryRatio = contrastRatio(secondary, bg)
            let label = style == .light ? "light" : "dark"
            #expect(secondaryRatio >= 4.5, "textSecondary on \(label)")

            for preset in AppAccentPreset.allCases {
                let tint = uiRGB(preset.tintColor, style: style)
                let tintRatio = contrastRatio(tint, bg)
                #expect(tintRatio >= 4.5)
                if style == .light {
                    let fill = uiRGB(preset.fillColor, style: style)
                    let fillRatio = contrastRatio(fill, bg)
                    #expect(fillRatio >= 4.5)
                }
            }
        }
    }

    @Test func sepiaAccentAndLinkAreDistinctHues() {
        let accent = uiRGB(ReadingTheme.sepia.accentColor, style: .light)
        let link = uiRGB(ReadingTheme.sepia.linkColor, style: .light)
        #expect((abs(accent.r - link.r) < 0.02 && abs(accent.g - link.g) < 0.02 && abs(accent.b - link.b) < 0.02) == false)
    }

    // MARK: - Contrast helpers

    private struct RGB {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
    }

    private func uiRGB(_ color: Color, style: UIUserInterfaceStyle) -> RGB {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let resolved = ui.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGB(r: r, g: g, b: b)
    }

    private func alphaBlend(_ fg: RGB, alpha: CGFloat, over bg: RGB) -> RGB {
        RGB(
            r: fg.r * alpha + bg.r * (1 - alpha),
            g: fg.g * alpha + bg.g * (1 - alpha),
            b: fg.b * alpha + bg.b * (1 - alpha)
        )
    }

    private func relativeLuminance(_ c: RGB) -> CGFloat {
        func lin(_ channel: CGFloat) -> CGFloat {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    private func contrastRatio(_ a: RGB, _ b: RGB) -> CGFloat {
        let l1 = relativeLuminance(a)
        let l2 = relativeLuminance(b)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    @Test func themeCSSGeneration() {
        let css = ReadingTheme.light.cssVariables
        #expect(css.contains("--bg-color"))
        #expect(css.contains("--text-color"))
        #expect(css.contains("--accent-color"))
        #expect(css.contains("--link-color"))
        #expect(css.contains("--code-bg"))
    }

    @Test func defaultThemeIsLight() {
        #expect(ReadingTheme.defaultTheme == .light)
    }
}
