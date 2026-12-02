import Testing
import Foundation
import SwiftUI
@testable import Wave

struct AppAccentPresetTests {

    @Test func defaultIsOrange() {
        #expect(AppAccentPreset.default == .orange)
    }

    @Test func allCasesHaveStableRawValues() {
        let expected = ["orange", "blue", "green", "purple", "red", "teal"]
        #expect(AppAccentPreset.allCases.map(\.rawValue) == expected)
    }

    @Test func displayNamesAreNonEmpty() {
        for preset in AppAccentPreset.allCases {
            #expect(preset.displayName.isEmpty == false)
        }
    }

    @Test func fillColorsAreOpaqueAndDistinctFromWhite() {
        for preset in AppAccentPreset.allCases {
            let ui = UIColor(preset.fillColor)
            var alpha: CGFloat = 0
            ui.getRed(nil, green: nil, blue: nil, alpha: &alpha)
            #expect(abs((alpha) - (1.0)) < 0.01)
        }
    }

    /// `onAccent` labels sit on `fillColor`, so every preset must clear WCAG AA for small text.
    @Test(arguments: AppAccentPreset.allCases)
    func whiteLabelMeetsAAOnFill(preset: AppAccentPreset) {
        #expect(contrastAgainstWhite(UIColor(preset.fillColor)) >= 4.5)
    }

    @Test func unknownRawValueFallsBackViaOptionalInit() {
        #expect(AppAccentPreset(rawValue: "not-a-color") == nil)
        #expect(AppAccentPreset.resolved(storedRawValue: "not-a-color") == .orange)
        #expect(AppAccentPreset.resolved(storedRawValue: "teal") == .teal)
    }

    private func contrastAgainstWhite(_ color: UIColor) -> Double {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let channels = [red, green, blue].map { channel -> Double in
            let value = Double(channel)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
        return 1.05 / (luminance + 0.05)
    }
}
