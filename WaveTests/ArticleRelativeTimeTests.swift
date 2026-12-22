import Testing
import Foundation
@testable import Wave

@MainActor
struct ArticleRelativeTimeTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func text(_ secondsAgo: TimeInterval, _ language: String) -> String {
        // The system separates number and unit with non-breaking spaces in
        // some languages; fold them so the expectations stay readable.
        ArticleRelativeTime.string(
            from: now.addingTimeInterval(-secondsAgo),
            now: now,
            locale: Locale(identifier: language)
        )
        .replacing("\u{202F}", with: " ")
        .replacing("\u{00A0}", with: " ")
    }

    @Test func hoursFollowTheLanguage() {
        #expect(text(10 * 3600, "en") == "10 hr ago")
        #expect(text(10 * 3600, "de") == "vor 10 Std.")
        #expect(text(10 * 3600, "es") == "hace 10 h")
        #expect(text(10 * 3600, "fr") == "il y a 10 h")
    }

    @Test func minutesAndDaysFollowTheLanguage() {
        #expect(text(5 * 60, "de") == "vor 5 Min.")
        #expect(text(3 * 86400, "de") == "vor 3 Tagen")
        #expect(text(5 * 60, "fr") == "il y a 5 min")
        #expect(text(3 * 86400, "es") == "hace 3 d")
    }

    /// Same spelling as the reading time beside it ("4 min"), in every region.
    @Test(arguments: ["en", "en_US", "en_GB", "en_AU", "en_CA", "en_DE"])
    func englishUnitsHaveNoPeriod(_ locale: String) {
        #expect(text(18 * 60, locale) == "18 min ago")
        #expect(text(2 * 3600, locale) == "2 hr ago")
        #expect(text(3 * 86400, locale) == "3 days ago")
    }

    @Test func partialUnitsAreRoundedDown() {
        #expect(text(119 * 60, "en") == "1 hr ago")
        #expect(text(47 * 3600, "en") == "1 day ago")
    }

    @Test func underAMinuteIsNow() {
        #expect(text(20, "en") == "now")
        #expect(text(20, "de") == "jetzt")
    }

    @Test func olderThanAWeekShowsTheDate() {
        let german = text(9 * 86400, "de")
        #expect(!german.contains("vor"))
        #expect(german.contains("2026"))
    }
}
