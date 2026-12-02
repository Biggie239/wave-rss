import Testing
@testable import Wave

/// Documents F-011: back chrome is shown for push navigation, hidden only
/// when the reader is hosted as the iPad three-column detail.
@MainActor
struct ReaderBackChromeTests {

    @Test func pushContextsKeepBackChrome() {
        #expect(ReaderBackChrome.showsBackButton(isIPadThreeColumnDetail: false) == true)
    }

    @Test func threeColumnDetailHidesBackChrome() {
        #expect(ReaderBackChrome.showsBackButton(isIPadThreeColumnDetail: true) == false)
    }
}
