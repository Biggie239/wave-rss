import Testing
import Foundation
@testable import Wave

/// Exercises RSSMapper through `FeedKitAdapter` so the test runs the full
/// FeedKit parse → RSSMapper → RSSFeedData chain. No direct FeedKit import
/// is needed in the test target.
@MainActor
struct RSSMapperTests {
    private let adapter = FeedKitAdapter()
    private let feedURL = URL(string: "https://example.com/feed.xml")!

    // MARK: - Basic RSS 2.0

    @Test func mapsBasicChannelAndItem() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Tech News</title>
            <link>https://example.com</link>
            <description>Latest tech news</description>
            <item>
              <title>Article One</title>
              <link>https://example.com/1</link>
              <guid>guid-1</guid>
              <pubDate>Mon, 01 Jan 2024 12:00:00 +0000</pubDate>
              <description>First article summary</description>
              <author>John Doe</author>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(result.title == "Tech News")
        #expect(result.description == "Latest tech news")
        #expect(result.siteURL == URL(string: "https://example.com"))
        #expect(result.articles.count == 1)

        let article = try #require(result.articles.first)
        #expect(article.title == "Article One")
        #expect(article.guid == "guid-1")
        #expect(article.url == URL(string: "https://example.com/1"))
        #expect(article.summary == "First article summary")
        #expect(article.author == "John Doe")
        #expect(article.contentEncoded == nil)
    }

    // MARK: - content:encoded separation

    @Test func populatesContentEncodedSeparatelyFromSummary() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
          <channel>
            <title>Test</title>
            <item>
              <title>Body Article</title>
              <link>https://example.com/1</link>
              <description>Short summary</description>
              <content:encoded><![CDATA[<p>Full article body with <strong>bold</strong>.</p>]]></content:encoded>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)

        // summary keeps the <description>; contentEncoded carries the body.
        #expect(article.summary == "Short summary")
        let content = try #require(article.contentEncoded)
        #expect(content.contains("<strong>bold</strong>"))
    }

    @Test func fallsBackToContentEncodedForSummaryWhenDescriptionMissing() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
          <channel>
            <title>Test</title>
            <item>
              <title>Body Only</title>
              <link>https://example.com/1</link>
              <content:encoded><![CDATA[<p>Just the body, <em>no</em> description.</p>]]></content:encoded>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.summary == "Just the body, no description.")
        #expect(article.contentEncoded != nil)
    }

    // MARK: - dc:creator

    @Test func fallsBackToDublinCoreCreatorForAuthor() throws {
        // Heise / Golem pattern: author in <dc:creator>, no <author>.
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/">
          <channel>
            <title>Tech</title>
            <item>
              <title>Article</title>
              <link>https://example.com/1</link>
              <dc:creator>Maria Müller</dc:creator>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)
        #expect(article.author == "Maria Müller")
    }

    // MARK: - Image extraction

    @Test func extractsMediaThumbnailAsImageURL() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
          <channel>
            <title>Test</title>
            <item>
              <title>With Thumb</title>
              <link>https://example.com/1</link>
              <media:thumbnail url="https://images.example.com/thumb.jpg"/>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)
        #expect(article.imageURL == URL(string: "https://images.example.com/thumb.jpg"))
    }

    @Test func extractsImageFromContentEncodedWhenDescriptionHasNone() throws {
        // WordPress-style feed: <description> is plain text, <content:encoded>
        // wraps the article body including the hero <img>. Regression test for
        // B.4 — the legacy parser found this image because it conflated
        // description with content:encoded; the FeedKit mapper must still
        // find it now that the two fields are properly separated.
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
          <channel>
            <title>WordPress-style</title>
            <item>
              <title>Hero in body</title>
              <link>https://example.com/post-1</link>
              <description><![CDATA[Plain teaser text without any HTML.]]></description>
              <content:encoded><![CDATA[<p><img src="https://images.example.com/hero.jpg" alt="Hero"/></p><p>Body text.</p>]]></content:encoded>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)
        #expect(article.imageURL == URL(string: "https://images.example.com/hero.jpg"))
    }

    @Test func prefersContentEncodedImageOverDescriptionImage() throws {
        // If both <description> AND <content:encoded> contain images, prefer
        // the content:encoded image — the body image is the canonical hero.
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
          <channel>
            <title>Both</title>
            <item>
              <title>Two images</title>
              <link>https://example.com/post-1</link>
              <description><![CDATA[<img src="https://images.example.com/teaser.jpg"/>Teaser.]]></description>
              <content:encoded><![CDATA[<p><img src="https://images.example.com/hero.jpg"/>Body.</p>]]></content:encoded>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)
        #expect(article.imageURL == URL(string: "https://images.example.com/hero.jpg"))
    }

    @Test func extractsImageEnclosure() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>Encl</title>
              <link>https://example.com/1</link>
              <enclosure url="https://images.example.com/cover.png" type="image/png" length="1234"/>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)
        #expect(article.imageURL == URL(string: "https://images.example.com/cover.png"))
    }

    // MARK: - Channel image / iconURL

    @Test func readsChannelImageAsIconURL() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Iconic</title>
            <link>https://example.com</link>
            <image>
              <url>https://example.com/icon.png</url>
              <title>Iconic</title>
              <link>https://example.com</link>
            </image>
            <item>
              <title>Article</title>
              <link>https://example.com/1</link>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        #expect(result.iconURL == URL(string: "https://example.com/icon.png"))
        #expect(result.title == "Iconic")
        #expect(result.siteURL == URL(string: "https://example.com"))
    }

    // MARK: - GUID fallback

    @Test func fallsBackToLinkAsGuidWhenMissing() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>No GUID</title>
              <link>https://example.com/permalink</link>
            </item>
          </channel>
        </rss>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let article = try #require(result.articles.first)
        #expect(article.guid == "https://example.com/permalink")
    }

    // MARK: - Feed-wide boilerplate banner exclusion

    /// GoogleWatchBlog pattern: every item's `<description>` carries the same
    /// recurring promo banner *first*, then the unique article hero. The banner
    /// filename here is deliberately *not* on `ImageFiltering`'s named deny
    /// list — it must be excluded purely by the feed-wide frequency detector,
    /// proving the generic backstop works even for banners we have not
    /// enumerated by name. Because the banner appears first in document order,
    /// the old single-pass parser would have wrongly picked it; the two-pass
    /// mapper must instead pick each item's unique hero.
    @Test func picksUniqueHeroNotRecurringBanner() throws {
        let banner = "https://gwb.de/wp-content/uploads/promo-strip-recurring.webp"
        let items = (0..<6).map { index in
            (
                title: "Item \(index)",
                description: """
                <img src="\(banner)"/>
                <img src="https://gwb.de/wp-content/uploads/hero-\(index)-1024x576.jpg"/>
                """
            )
        }
        let xml = Self.feedXML(items: items)

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        #expect(result.articles.count == 6)

        for (index, article) in result.articles.enumerated() {
            let image = try #require(article.imageURL, "Item \(index) lost its hero")
            #expect(image.lastPathComponent == "hero-\(index)-1024x576.jpg")
            #expect(image.absoluteString != banner)
        }
    }

    /// `pick(...)` fallback end-to-end: an item whose *only* candidate is the
    /// frequency-detected feed-wide banner still gets the banner rather than a
    /// blank card. Item 0 has only the banner; items 1–5 each have a unique
    /// hero (so the banner recurs feed-wide and is flagged as boilerplate).
    /// The banner is again *not* on the named deny list, so it survives
    /// `ImageFiltering` and reaches the candidate list as a real fallback.
    @Test func itemWithOnlyBannerStillGetsBannerAsFallback() throws {
        let banner = "https://gwb.de/wp-content/uploads/promo-strip-recurring.webp"
        var items = [(title: "Banner only", description: "<img src=\"\(banner)\"/>")]
        items += (1..<6).map { index in
            (
                title: "Item \(index)",
                description: """
                <img src="https://gwb.de/wp-content/uploads/hero-\(index)-1024x576.jpg"/>
                <img src="\(banner)"/>
                """
            )
        }
        let xml = Self.feedXML(items: items)

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        #expect(result.articles.count == 6)

        let bannerOnly = try #require(result.articles.first)
        #expect(bannerOnly.imageURL?.absoluteString == banner)
    }

    // MARK: - Fixture builder

    /// Builds a minimal RSS 2.0 document from `(title, description)` pairs.
    /// Descriptions are wrapped in CDATA so inline `<img>` HTML survives the
    /// XML parse the way real WordPress feeds ship it.
    private static func feedXML(items: [(title: String, description: String)]) -> String {
        let itemsXML = items.enumerated().map { index, item in
            """
              <item>
                <title>\(item.title)</title>
                <link>https://gwb.de/post-\(index)</link>
                <description><![CDATA[\(item.description)]]></description>
              </item>
            """
        }.joined(separator: "\n")

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>GoogleWatchBlog</title>
            <link>https://gwb.de</link>
        \(itemsXML)
          </channel>
        </rss>
        """
    }
}
