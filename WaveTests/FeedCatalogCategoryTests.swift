import Testing
import Foundation
@testable import Wave

/// B-037: reading stats take a feed's category from the shipped catalogs
/// before guessing from the title.
@Suite(.tags(.feedCatalog))
@MainActor
struct FeedCatalogCategoryTests {
    @Test func catalogFeedsCarryTheirCategoryInEveryLanguage() throws {
        // Titles the keyword heuristic cannot place.
        #expect(ReadingStatsService.detectCategory(feedTitle: "Golem.de") == "Sonstiges")
        #expect(ReadingStatsService.detectCategory(feedTitle: "kicker") == "Sonstiges")

        let cases = [
            ("https://rss.golem.de/rss.php?feed=RSS2.0", "Golem.de", "Technologie"),
            ("https://newsfeed.kicker.de/news/aktuell", "kicker", "Sport"),
            ("https://www.xataka.com/feedburner.xml", "Xataka", "Technologie"),
            ("https://www.futura-sciences.com/rss/actualites.xml", "Futura", "Wissenschaft"),
            ("https://variety.com/feed/", "Variety", "Unterhaltung")
        ]
        for (urlString, title, expected) in cases {
            let url = try #require(URL(string: urlString))
            #expect(ReadingStatsService.category(feedURL: url, feedTitle: title) == expected, "\(title)")
        }
    }

    @Test func storedURLMayDifferInSchemeHostPrefixAndSlash() throws {
        let stored = try #require(URL(string: "http://www.variety.com/feed"))
        #expect(FeedRecommendationService.catalogCategory(forFeedURL: stored) == "Unterhaltung")
    }

    @Test func everyCatalogFeedResolvesToItsOwnCategory() throws {
        for language in FeedRecommendationService.catalogLanguages {
            for category in FeedRecommendationService.loadCatalog(language: language) {
                for feed in category.feeds {
                    let url = try #require(URL(string: feed.url))
                    #expect(FeedRecommendationService.catalogCategory(forFeedURL: url) == category.name, "\(language) \(feed.title)")
                }
            }
        }
    }

    @Test func otherFeedsAreStillGuessedFromTheTitle() throws {
        let url = try #require(URL(string: "https://example.com/feed.xml"))
        #expect(FeedRecommendationService.catalogCategory(forFeedURL: url) == nil)
        #expect(ReadingStatsService.category(feedURL: url, feedTitle: "BBC News") == "Nachrichten")
        #expect(ReadingStatsService.category(feedURL: url, feedTitle: "Mein Blog") == "Sonstiges")
    }
}
