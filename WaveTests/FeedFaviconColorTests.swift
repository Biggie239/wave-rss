import Foundation
import Testing
@testable import Wave

/// The letter icon of a feed keeps its color across launches (B-102).
struct FeedFaviconColorTests {
    /// Fixed values, computed outside the app. A per-launch seed such as
    /// `hashValue` cannot meet them; changing them recolors users' feeds.
    @Test(arguments: [
        ("https://www.heise.de/rss/heise-atom.xml", 7),
        ("https://rss.golem.de/rss.php?feed=RSS2.0", 4),
        ("https://example.org/feed", 5),
    ])
    func colorIsFixedPerFeed(urlString: String, expected: Int) throws {
        let url = try #require(URL(string: urlString))
        #expect(FeedFaviconView.colorIndex(for: url, colorCount: 11) == expected)
    }

    @Test func recommendedFeedsUseEveryColor() {
        let urls = FeedRecommendationService.catalogLanguages
            .flatMap { FeedRecommendationService.loadCatalog(language: $0) }
            .flatMap(\.feeds)
            .compactMap { URL(string: $0.url) }
        let used = Set(urls.map { FeedFaviconView.colorIndex(for: $0, colorCount: 11) })
        #expect(used == Set(0..<11))
    }
}
