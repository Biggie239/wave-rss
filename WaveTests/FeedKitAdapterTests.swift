import Testing
import Foundation
@testable import Wave

/// `RSSParser.parse` delegates to the FeedKit-backed adapter.
struct FeedKitAdapterTests {
    private let validRSS: Data = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Routing Test</title>
            <item>
              <title>Article</title>
              <link>https://example.com/1</link>
            </item>
          </channel>
        </rss>
        """.utf8)

    private let feedURL = URL(string: "https://example.com/feed.xml")!

    @Test func parseReturnsFeedKitResult() throws {
        let result = try RSSParser().parse(data: validRSS, feedURL: feedURL)

        #expect(result.title == "Routing Test")
        #expect(result.articles.count == 1)
        #expect(result.articles.first?.title == "Article")
    }

    @Test func parseThrowsRSSErrorOnMalformedInput() {
        let garbage = Data("not a feed at all".utf8)

        #expect(throws: RSSError.self) {
            try RSSParser().parse(data: garbage, feedURL: feedURL)
        }
    }

    @Test func keepsAFeedWithAnUnreadableDate() throws {
        // B-036 (decided with the product owner, 2026-10-11): one unreadable
        // pubDate no longer refuses the whole feed. FeedKit itself still
        // fails on it; the adapter retries with the date removed and the
        // article falls back to the fetch time.
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>Bad Date</title>
              <link>https://example.com/1</link>
              <pubDate>not-a-date</pubDate>
            </item>
          </channel>
        </rss>
        """
        let before = Date()
        let feed = try RSSParser().parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(feed.articles.first)

        #expect(feed.articles.count == 1)
        #expect(article.title == "Bad Date")
        #expect(article.publishedAt >= before)
    }
}
