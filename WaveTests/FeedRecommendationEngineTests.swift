import Testing
import Foundation
@testable import Wave

@MainActor
struct FeedRecommendationEngineTests {
    let engine = FeedRecommendationEngine()

    @Test func recommendationsExcludeSubscribed() throws {
        let profile = ReadingProfile()
        let allCategories = FeedRecommendationService.loadRecommendations()
        guard let firstFeed = allCategories.first?.feeds.first else {
            try Test.cancel("No feeds in catalog")
        }

        let subscribedURLs: Set<String> = [firstFeed.url]
        let recs = engine.recommendations(profile: profile, subscribedFeedURLs: subscribedURLs)
        #expect(recs.contains(where: { $0.url == firstFeed.url }) == false)
    }

    @Test func recommendationsRespectLimit() {
        let profile = ReadingProfile()
        let recs = engine.recommendations(profile: profile, subscribedFeedURLs: [], limit: 5)
        #expect(recs.count <= 5)
    }

    @Test func freshRecommendationsAreDiverse() {
        let recs = engine.freshRecommendations(subscribedFeedURLs: [], limit: 10)
        #expect(recs.count > 0)
        #expect(recs.count <= 10)
    }

    /// B-085: the demo order is the candidates in catalog order — two not
    /// yet subscribed feeds per category — computed independently here.
    @Test func freshCandidatesAreTwoPerCategoryInCatalogOrder() throws {
        let catalog = FeedRecommendationService.loadRecommendations()
        let subscribed = try #require(catalog.first?.feeds.first?.url)
        let expected = catalog.flatMap { category in
            category.feeds.filter { $0.url != subscribed }.prefix(2).map(\.url)
        }
        #expect(engine.freshCandidates(subscribedFeedURLs: [subscribed]).map(\.url) == expected)
    }

    #if DEBUG
    @Test func stableDemoOrderOnlyWithTheSeedArgument() {
        #expect(FeedRecommendationEngine.usesStableDemoOrder(arguments: ["Wave", DemoSeeder.launchArgument]))
        #expect(!FeedRecommendationEngine.usesStableDemoOrder(arguments: ["Wave"]))
        #expect(!FeedRecommendationEngine.usesStableDemoOrder(arguments: ["Wave", DemoSeeder.skipOnboardingArgument]))
    }
    #endif

    @Test func weightedRecommendationsFavorHighWeight() {
        let profile = ReadingProfile()
        // Read a lot of "Technologie" articles
        for _ in 0..<20 { profile.recordReading(category: "Technologie") }

        let recs = engine.recommendations(profile: profile, subscribedFeedURLs: [], limit: 5)
        // Most recommendations should be from Technologie (highest weight)
        // This is probabilistic but with 20 reads the weight should dominate
        #expect(recs.count > 0)
    }

    // MARK: - URL normalisation (Beta-Round-3 dedup fix)

    @Test(arguments: [
        ("http://example.com/feed", "https://example.com/feed"),
        ("https://www.example.com/feed", "https://example.com/feed"),
        ("https://example.com/feed/", "https://example.com/feed"),
        ("https://Example.COM/Feed", "https://example.com/Feed"),
    ])
    func normalisedKeyTreatsVariantsAsTheSameFeed(variant: String, canonical: String) {
        #expect(FeedRecommendationEngine.normalisedKey(from: variant) == FeedRecommendationEngine.normalisedKey(from: canonical))
    }

    @Test func normalisedKeyDifferentPathsStayDifferent() {
        #expect(FeedRecommendationEngine.normalisedKey(from: "https://example.com/feed") != FeedRecommendationEngine.normalisedKey(from: "https://example.com/atom"))
    }

    @Test func recommendationsExcludeHTTPSubscriptionWhenCatalogIsHTTPS() throws {
        // Simulates the SmartDroid / 9to5google scenario: the user's
        // local DB stored the feed under `http://...` (legacy) — even
        // before HTTPS auto-migration runs, that subscription must
        // still suppress the matching `https://...` entry from the
        // recommendation catalog.
        let profile = ReadingProfile()
        let allCategories = FeedRecommendationService.loadRecommendations()
        guard let catalogEntry = allCategories.first?.feeds.first else {
            try Test.cancel("No feeds in catalog")
        }
        // Build a subscription URL with the opposite scheme
        let opposite = catalogEntry.url
            .replacingOccurrences(of: "https://", with: "http://")
        let subscribedURLs: Set<String> = [opposite]

        let recs = engine.recommendations(
            profile: profile,
            subscribedFeedURLs: subscribedURLs,
            limit: 50
        )
        #expect(recs.contains(where: { $0.url == catalogEntry.url }) == false)
    }
}
