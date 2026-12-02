import Testing
import Foundation
@testable import Wave

@Suite(.tags(.feedCatalog))
struct FeedCatalogHealthTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func feed(articles count: Int, newestDaysAgo: Double = 1) -> RSSFeedData {
        let articles = (0..<count).map { index in
            ArticleData(
                guid: "g\(index)",
                title: "Title \(index)",
                author: nil,
                publishedAt: now.addingTimeInterval(-(newestDaysAgo + Double(index)) * 86400),
                url: URL(string: "https://example.com/\(index)")!,
                summary: nil,
                imageURL: nil
            )
        }
        return RSSFeedData(title: "Feed", description: nil, siteURL: nil, iconURL: nil, articles: articles)
    }

    @Test func healthyFeedHasNoProblems() {
        #expect(FeedCatalogHealth.contentProblems(for: .parsed(feed(articles: 10)), now: now).isEmpty)
        #expect(FeedCatalogHealth.addressProblems(for: "https://example.com/feed", allURLStrings: ["https://example.com/feed"]).isEmpty)
    }

    @Test func emptyOrNearlyEmptyFeedIsReported() {
        #expect(FeedCatalogHealth.contentProblems(for: .parsed(feed(articles: 0)), now: now) == [.tooFewArticles(0)])
        #expect(FeedCatalogHealth.contentProblems(for: .parsed(feed(articles: 4)), now: now) == [.tooFewArticles(4)])
    }

    @Test func abandonedFeedIsReported() {
        #expect(FeedCatalogHealth.contentProblems(for: .parsed(feed(articles: 10, newestDaysAgo: 90)), now: now) == [.stale(days: 90)])
    }

    @Test func ageLimitIsExactlyThirtyDays() {
        #expect(FeedCatalogHealth.contentProblems(for: .parsed(feed(articles: 10, newestDaysAgo: 30)), now: now).isEmpty)
        #expect(FeedCatalogHealth.contentProblems(for: .parsed(feed(articles: 10, newestDaysAgo: 30.5)), now: now) == [.stale(days: 30)])
    }

    @Test func failuresAreReportedAsTheyHappened() {
        #expect(FeedCatalogHealth.contentProblems(for: .httpStatus(404), now: now) == [.httpStatus(404)])
        #expect(FeedCatalogHealth.contentProblems(for: .unreadable, now: now) == [.unreadable])
        #expect(FeedCatalogHealth.contentProblems(for: .unreachable("timeout"), now: now) == [.unreachable("timeout")])
    }

    @Test func plainHTTPAndInvalidAddressesAreReported() {
        let all = ["http://rss.cnn.com/rss/top.rss", "https://example.com/feed"]
        #expect(FeedCatalogHealth.addressProblems(for: all[0], allURLStrings: all) == [.notHTTPS])
        #expect(FeedCatalogHealth.addressProblems(for: "not a url", allURLStrings: all) == [.invalidURL])
    }

    @Test func sameEndpointWrittenDifferentlyIsADuplicate() {
        let all = ["https://Example.com/feed/", "http://example.com/feed", "https://example.com/feed#two"]
        #expect(FeedCatalogHealth.addressProblems(for: all[0], allURLStrings: all) == [.duplicate])
        #expect(FeedCatalogHealth.addressProblems(for: all[2], allURLStrings: all) == [.duplicate])
    }

    @Test func differentPathsAndQueriesAreDifferentFeeds() {
        let all = ["https://example.com/News", "https://example.com/news", "https://example.com/feed?c=A", "https://example.com/feed?c=a"]
        for urlString in all {
            #expect(FeedCatalogHealth.addressProblems(for: urlString, allURLStrings: all).isEmpty)
        }
    }
}
