import Testing
import Foundation
@testable import Wave

@MainActor
struct IPadColumnWidthPreferencesTests {

    @Test func clampSidebarRespectsRange() {
        #expect(IPadColumnWidthPreferences.clampSidebar(100) == IPadColumnWidthPreferences.sidebarMin)
        #expect(IPadColumnWidthPreferences.clampSidebar(999) == IPadColumnWidthPreferences.sidebarMax)
        #expect(IPadColumnWidthPreferences.clampSidebar(260) == 260)
    }

    @Test func clampContentRespectsRange() {
        #expect(IPadColumnWidthPreferences.clampContent(100) == IPadColumnWidthPreferences.contentMin)
        #expect(IPadColumnWidthPreferences.clampContent(999) == IPadColumnWidthPreferences.contentMax)
        #expect(IPadColumnWidthPreferences.clampContent(420) == 420)
    }

    @Test func clampRejectsNonFiniteValues() {
        #expect(
            IPadColumnWidthPreferences.clamp(
                .nan,
                to: IPadColumnWidthPreferences.sidebarRange,
                fallback: IPadColumnWidthPreferences.sidebarIdealDefault
            ) == IPadColumnWidthPreferences.sidebarIdealDefault
        )
        #expect(
            IPadColumnWidthPreferences.clamp(
                .infinity,
                to: IPadColumnWidthPreferences.contentRange,
                fallback: IPadColumnWidthPreferences.contentIdealDefault
            ) == IPadColumnWidthPreferences.contentIdealDefault
        )
    }

    /// Documents the F-010 commit contract: live updates may change freely;
    /// persistence helpers always round-trip through clamp before storage.
    @Test func commitPathClampsBeforePersist() {
        let dragged = 180.0
        let committed = IPadColumnWidthPreferences.clampSidebar(dragged)
        #expect(committed == IPadColumnWidthPreferences.sidebarMin)

        let wide = 900.0
        #expect(IPadColumnWidthPreferences.clampContent(wide) == IPadColumnWidthPreferences.contentMax)
    }

    @Test func contentMinimumKeepsListChromeReadable() {
        // F-017: middle column must stay wide enough for Ungelesen/Alle + rows.
        #expect(IPadColumnWidthPreferences.contentMin >= 380)
        #expect(IPadColumnWidthPreferences.sidebarMin >= 240)
        #expect(IPadColumnWidthPreferences.contentMin <= IPadColumnWidthPreferences.contentIdealDefault)
    }
}
