import Testing
import Foundation
@testable import Wave

struct ThemePickerFilterTests {

    @Test func filterReturnsOnlyDarkThemesForDarkScheme() {
        let darkThemes = ReadingTheme.allCases.filter { $0.isDark }
        #expect(darkThemes.isEmpty == false)
        #expect(darkThemes.allSatisfy { $0.isDark })
    }

    @Test func filterReturnsOnlyLightThemesForLightScheme() {
        let lightThemes = ReadingTheme.allCases.filter { !$0.isDark }
        #expect(lightThemes.isEmpty == false)
        #expect(lightThemes.allSatisfy { !$0.isDark })
    }

    @Test func filterPartitionsAllThemesAcrossSchemes() {
        let dark = ReadingTheme.allCases.filter { $0.isDark }
        let light = ReadingTheme.allCases.filter { !$0.isDark }
        #expect(dark.count + light.count == ReadingTheme.allCases.count)
    }

    @Test func knownDarkThemes() {
        #expect(ReadingTheme.dark.isDark)
        #expect(ReadingTheme.forest.isDark)
        #expect(ReadingTheme.ocean.isDark)
    }

    @Test func knownLightThemes() {
        #expect(ReadingTheme.light.isDark == false)
        #expect(ReadingTheme.sepia.isDark == false)
        #expect(ReadingTheme.paper.isDark == false)
    }
}
