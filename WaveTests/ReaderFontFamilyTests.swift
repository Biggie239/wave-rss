import Testing
import Foundation
import SwiftUI
import UIKit
@testable import Wave

struct ReaderFontFamilyTests {

    @Test func allFontsHaveUniqueDisplayNames() {
        let names = ReaderFontFamily.allCases.map(\.displayName)
        #expect(names.count == Set(names).count)
    }

    @Test func fontCount() {
        #expect(ReaderFontFamily.allCases.count == 5)
    }

    @Test func defaultFontIsSFPro() {
        #expect(ReaderFontFamily.defaultFont == .sfPro)
    }

    @Test func chromeFontFollowsTheDynamicTypeSizeItIsGiven() {
        for family in ReaderFontFamily.allCases {
            let regular = family.chromeUIFont(size: 15, weight: .medium, dynamicTypeSize: .large)
            let larger = family.chromeUIFont(size: 15, weight: .medium, dynamicTypeSize: .accessibility5)

            #expect(abs(regular.pointSize - 15) < 0.01)
            #expect(larger.pointSize > regular.pointSize * 2)
        }
    }

    @Test func chromeFontsPickTheClosestTextStyle() {
        #expect(ReaderFontFamily.textStyle(forDesignSize: 10) == .caption2)
        #expect(ReaderFontFamily.textStyle(forDesignSize: 12) == .caption)
        #expect(ReaderFontFamily.textStyle(forDesignSize: 15) == .subheadline)
        #expect(ReaderFontFamily.textStyle(forDesignSize: 17) == .body)
        #expect(ReaderFontFamily.textStyle(forDesignSize: 28) == .title)
        #expect(ReaderFontFamily.textStyle(forDesignSize: 34) == .largeTitle)
    }

    @Test func scaledBodyAndHeadingFontsReturnFont() {
        for family in ReaderFontFamily.allCases {
            _ = family.scaledBodyFont(size: 17)
            _ = family.scaledHeadingFont(size: 24)
        }
    }

    @Test func scaledPointSizeGrowsUnderLargerContentSizeCategory() {
        let base: CGFloat = 17
        let large = UITraitCollection(preferredContentSizeCategory: .large)
        let xxxL = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)

        let atLarge = ReaderFontFamily.scaledPointSize(base, compatibleWith: large)
        let atAccessibility = ReaderFontFamily.scaledPointSize(base, compatibleWith: xxxL)

        #expect(abs((atLarge) - (base)) < 0.01)
        #expect(atAccessibility > atLarge)
    }

    @Test func scaledDesignUIFontGrowsUnderLargerContentSizeCategory() {
        let family = ReaderFontFamily.sfPro
        let large = UITraitCollection(preferredContentSizeCategory: .large)
        let xxxL = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)

        let atLarge = family.scaledDesignUIFont(size: 17, compatibleWith: large)
        let atAccessibility = family.scaledDesignUIFont(size: 17, compatibleWith: xxxL)

        #expect(atAccessibility.pointSize > atLarge.pointSize)
    }

    @Test func unscaledChromeDesignUIFontIgnoresContentSizeCategory() {
        let family = ReaderFontFamily.sfPro
        let large = UITraitCollection(preferredContentSizeCategory: .large)
        let xxxL = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)

        var atLarge: CGFloat = 0
        var atAccessibility: CGFloat = 0
        large.performAsCurrent {
            atLarge = family.designUIFont(size: 17).pointSize
        }
        xxxL.performAsCurrent {
            atAccessibility = family.designUIFont(size: 17).pointSize
        }

        #expect(abs((atLarge) - (17)) < 0.01)
        #expect(abs((atAccessibility) - (17)) < 0.01)
        #expect(abs((atLarge) - (atAccessibility)) < 0.01)
    }

    @Test func cSSFontFamilyName() {
        #expect(ReaderFontFamily.newYork.cssFontFamily.contains("New York"))
        #expect(ReaderFontFamily.sfMono.cssFontFamily.contains("monospace"))
    }
}
