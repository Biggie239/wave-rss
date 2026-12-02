import Testing
import Foundation
@testable import Wave

/// Offline shape checks for the shipped recommended-feed catalogs (F-018).
/// Whether the feeds are alive is the job of `FeedCatalogLiveCheckTests`.
@Suite(.tags(.feedCatalog))
@MainActor
struct FeedCatalogStructureTests {
    private let categoryNames = ["Technologie", "Nachrichten", "Wissenschaft", "Sport", "Unterhaltung"]

    @Test(arguments: FeedRecommendationService.catalogLanguages)
    func everyLanguageHasFiveCategoriesOfTenFeeds(_ language: String) {
        let catalog = FeedRecommendationService.loadCatalog(language: language)

        #expect(catalog.map(\.name) == categoryNames)
        for category in catalog {
            #expect(category.feeds.count == 10, "\(language) \(category.name)")
        }
    }

    @Test(arguments: FeedRecommendationService.catalogLanguages)
    func everyFeedIsHTTPSUniqueAndDescribed(_ language: String) {
        let feeds = FeedRecommendationService.loadCatalog(language: language).flatMap(\.feeds)
        let urlStrings = feeds.map(\.url)

        for feed in feeds {
            #expect(FeedCatalogHealth.addressProblems(for: feed.url, allURLStrings: urlStrings).isEmpty, "\(language) \(feed.title)")
            #expect(!feed.title.isEmpty)
            #expect(!feed.description.isEmpty, "\(language) \(feed.title)")
        }
    }

    @Test func catalogLanguageFollowsTheAppLanguage() {
        #expect(FeedRecommendationService.catalogLanguage(preferredLocalizations: ["de"]) == "de")
        #expect(FeedRecommendationService.catalogLanguage(preferredLocalizations: ["fr-CA", "en"]) == "fr")
        #expect(FeedRecommendationService.catalogLanguage(preferredLocalizations: ["es-419"]) == "es")
    }

    @Test func otherLanguagesGetTheEnglishCatalog() {
        #expect(FeedRecommendationService.catalogLanguage(preferredLocalizations: ["it", "pt-BR"]) == "en")
        #expect(FeedRecommendationService.catalogLanguage(preferredLocalizations: []) == "en")
    }

    @Test func englishAdditionFollowsTheLocalFeeds() throws {
        let local = FeedRecommendationService.loadRecommendations(language: "de", includingEnglish: false)
        let combined = FeedRecommendationService.loadRecommendations(language: "de", includingEnglish: true)
        let english = FeedRecommendationService.loadCatalog(language: "en")

        #expect(combined.map(\.name) == categoryNames)
        for (index, category) in combined.enumerated() {
            #expect(Array(category.feeds.prefix(10)) == local[index].feeds)
            #expect(Array(category.feeds.dropFirst(10)) == english[index].feeds)
        }
    }

    @Test func englishCatalogIsNotDoubled() {
        let english = FeedRecommendationService.loadRecommendations(language: "en", includingEnglish: true)
        #expect(english.allSatisfy { $0.feeds.count == 10 })
    }
}
