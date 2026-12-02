import Testing
import Foundation
@testable import Wave

struct ArticleCardAccessibilityValueTests {

    @Test func unreadOnly() {
        let value = ArticleCardAccessibilityValue.make(
            isRead: false,
            isStarred: false,
            isReadLater: false,
            isDownloaded: false,
            readingProgress: nil
        )
        #expect(value == String(localized: "Ungelesen"))
    }

    @Test func readWithAllFlags() {
        let value = ArticleCardAccessibilityValue.make(
            isRead: true,
            isStarred: true,
            isReadLater: true,
            isDownloaded: true,
            readingProgress: nil
        )
        #expect(value == [
                String(localized: "Gelesen"),
                String(localized: "Favorit"),
                String(localized: "Später lesen"),
                String(localized: "Heruntergeladen")
            ].joined(separator: ", "))
    }

    @Test func inProgressPercentIncluded() {
        let value = ArticleCardAccessibilityValue.make(
            isRead: false,
            isStarred: false,
            isReadLater: false,
            isDownloaded: false,
            readingProgress: 0.42
        )
        let format = String(localized: "%lld Prozent gelesen")
        let expectedProgress = String(format: format, locale: .current, 42)
        #expect(value == "\(String(localized: "Ungelesen")), \(expectedProgress)")
    }

    @Test func progressBoundsOmitPercent() {
        #expect(ArticleCardAccessibilityValue.includesProgress(0.05) == false)
        #expect(ArticleCardAccessibilityValue.includesProgress(0.95) == false)
        #expect(ArticleCardAccessibilityValue.includesProgress(0.04) == false)
        #expect(ArticleCardAccessibilityValue.includesProgress(0.96) == false)
        #expect(ArticleCardAccessibilityValue.includesProgress(0.06))
        #expect(ArticleCardAccessibilityValue.includesProgress(0.94))

        let low = ArticleCardAccessibilityValue.make(
            isRead: false,
            isStarred: false,
            isReadLater: false,
            isDownloaded: false,
            readingProgress: 0.05
        )
        let high = ArticleCardAccessibilityValue.make(
            isRead: false,
            isStarred: false,
            isReadLater: false,
            isDownloaded: false,
            readingProgress: 0.95
        )
        #expect(low == String(localized: "Ungelesen"))
        #expect(high == String(localized: "Ungelesen"))
    }
}
