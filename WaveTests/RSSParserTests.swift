import Testing
import Foundation
@testable import Wave

@MainActor
struct RSSParserTests {
    private var parser: RSSParser { RSSParser() }

    // MARK: - RSS 2.0 Tests

    @Test func parseValidRSS2Feed() throws {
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
            <item>
              <title>Article Two</title>
              <link>https://example.com/2</link>
              <guid>guid-2</guid>
              <pubDate>Tue, 02 Jan 2024 12:00:00 +0000</pubDate>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "Tech News")
        #expect(result.description == "Latest tech news")
        #expect(result.siteURL == URL(string: "https://example.com"))
        #expect(result.articles.count == 2)
    }

    @Test func parseArticleFields() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>Full Article</title>
              <link>https://example.com/full</link>
              <guid>unique-guid-123</guid>
              <pubDate>Wed, 10 Jan 2024 08:30:00 +0000</pubDate>
              <description>A detailed summary of the article</description>
              <author>Jane Smith</author>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.guid == "unique-guid-123")
        #expect(article.title == "Full Article")
        #expect(article.author == "Jane Smith")
        #expect(article.url == URL(string: "https://example.com/full"))
        #expect(article.summary == "A detailed summary of the article")
    }

    // MARK: - Atom Feed Tests

    @Test func parseValidAtomFeed() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Atom Blog</title>
          <subtitle>A blog about things</subtitle>
          <link href="https://blog.example.com"/>
          <entry>
            <title>Atom Entry</title>
            <link href="https://blog.example.com/entry-1"/>
            <id>urn:uuid:atom-entry-1</id>
            <published>2024-01-15T10:00:00Z</published>
            <summary>Summary of the entry</summary>
            <author><name>Atom Author</name></author>
          </entry>
        </feed>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://blog.example.com/feed")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "Atom Blog")
        #expect(result.description == "A blog about things")
        #expect(result.siteURL == URL(string: "https://blog.example.com"))
        #expect(result.articles.count == 1)

        let entry = try #require(result.articles.first)
        #expect(entry.title == "Atom Entry")
        #expect(entry.url == URL(string: "https://blog.example.com/entry-1"))
        #expect(entry.guid == "urn:uuid:atom-entry-1")
    }

    // MARK: - Edge Cases

    @Test func parseMissingOptionalFields() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Minimal Feed</title>
            <item>
              <title>Minimal Article</title>
              <link>https://example.com/minimal</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.author == nil)
        #expect(article.imageURL == nil)
        // Missing pubDate falls back to current date
        #expect(article.publishedAt != nil)
    }

    @Test func parseEmptyFeed() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Empty Feed</title>
            <link>https://example.com</link>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "Empty Feed")
        #expect(result.articles.count == 0)
    }

    @Test func parseArticleMissingLinkSkipped() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>No Link Article</title>
            </item>
            <item>
              <title>Valid Article</title>
              <link>https://example.com/valid</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.articles.count == 1)
        #expect(result.articles.first?.title == "Valid Article")
    }

    @Test func parseArticleMissingTitleSkipped() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <link>https://example.com/no-title</link>
            </item>
            <item>
              <title>Has Title</title>
              <link>https://example.com/has-title</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.articles.count == 1)
        #expect(result.articles.first?.title == "Has Title")
    }

    @Test func parseGUIDFallbackToLink() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>No GUID</title>
              <link>https://example.com/article-url</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.guid == "https://example.com/article-url")
    }

    // MARK: - Date Parsing

    @Test func parseDateRFC2822() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>RFC Date</title>
              <link>https://example.com/1</link>
              <pubDate>Sat, 15 Jun 2024 14:30:00 +0000</pubDate>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: article.publishedAt)
        #expect(components.year == 2024)
        #expect(components.month == 6)
        #expect(components.day == 15)
    }

    @Test func parseDateISO8601() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>ISO Date</title>
            <link href="https://example.com/1"/>
            <id>1</id>
            <published>2024-03-20T09:15:00Z</published>
          </entry>
        </feed>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: article.publishedAt)
        #expect(components.year == 2024)
        #expect(components.month == 3)
        #expect(components.day == 20)
    }

    // MARK: - HTML Entity Decoding

    @Test func parseHTMLEntityDecoding() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>News &amp; Updates</title>
            <item>
              <title>Tom &amp; Jerry&#39;s &quot;Adventure&quot;</title>
              <link>https://example.com/1</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "News & Updates")
        #expect(result.articles.first?.title == "Tom & Jerry's \"Adventure\"")
    }

    // MARK: - Image Extraction

    @Test func parseMediaThumbnail() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
          <channel>
            <title>Test</title>
            <item>
              <title>With Image</title>
              <link>https://example.com/1</link>
              <media:thumbnail url="https://images.example.com/thumb.jpg"/>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.imageURL == URL(string: "https://images.example.com/thumb.jpg"))
    }

    @Test func parseImageFromDescriptionHTML() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>HTML Image</title>
              <link>https://example.com/1</link>
              <description>&lt;p&gt;Text &lt;img src="https://images.example.com/photo.jpg"&gt;&lt;/p&gt;</description>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.imageURL == URL(string: "https://images.example.com/photo.jpg"))
    }

    @Test func filterTrackingPixels() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>Tracking Pixel</title>
              <link>https://example.com/1</link>
              <description>&lt;img src="https://tracker.example.com/1x1.gif"&gt;&lt;img data-src="https://images.example.com/real.jpg"&gt;</description>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        // Should skip the 1x1 tracking pixel and find the data-src image
        #expect(article.imageURL == URL(string: "https://images.example.com/real.jpg"))
    }

    @Test func parseEnclosureImage() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>Enclosure</title>
              <link>https://example.com/1</link>
              <enclosure url="https://images.example.com/cover.png" type="image/png"/>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.imageURL == URL(string: "https://images.example.com/cover.png"))
    }

    // MARK: - Error Cases

    @Test func parseMalformedXMLThrows() {
        let xml = "this is not xml at all <><><<<>"
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        #expect(throws: RSSError.self) {
            try parser.parse(data: data, feedURL: feedURL)
        }
    }

    @Test func parseFeedWithUntitledDefault() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <item>
              <title>Only Article</title>
              <link>https://example.com/1</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "Untitled Feed")
    }

    // MARK: - Feed Icon URL

    @Test func parsesFeedImageURL() throws {
        // RSS 2.0 with <image><url>
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Iconic Feed</title>
            <link>https://example.com</link>
            <image>
              <url>https://example.com/feed-icon.png</url>
              <title>Iconic Feed</title>
              <link>https://example.com</link>
            </image>
            <item>
              <title>Article</title>
              <link>https://example.com/1</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.iconURL == URL(string: "https://example.com/feed-icon.png"))
        // Channel-level title and link should not be overwritten by <image><title> / <image><link>
        #expect(result.title == "Iconic Feed")
        #expect(result.siteURL == URL(string: "https://example.com"))
    }

    @Test func parsesAtomFeedIconURL() throws {
        // Atom feed with <icon>
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Atom Iconic</title>
          <link href="https://atom.example.com"/>
          <icon>https://example.com/atom-icon.png</icon>
          <entry>
            <title>Atom Entry</title>
            <link href="https://atom.example.com/1"/>
            <id>1</id>
          </entry>
        </feed>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://atom.example.com/feed")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.iconURL == URL(string: "https://example.com/atom-icon.png"))
    }

    @Test func atomLogoFallbackWhenNoIcon() throws {
        // Atom feed with only <logo> (no <icon>) — logo should be used as fallback
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Logo Only</title>
          <link href="https://logo.example.com"/>
          <logo>https://example.com/atom-logo.png</logo>
          <entry>
            <title>Entry</title>
            <link href="https://logo.example.com/1"/>
            <id>1</id>
          </entry>
        </feed>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://logo.example.com/feed")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.iconURL == URL(string: "https://example.com/atom-logo.png"))
    }

    @Test func atomIconWinsOverLogo() throws {
        // Both <icon> and <logo> present — <icon> should win regardless of element order
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Both</title>
          <link href="https://both.example.com"/>
          <logo>https://example.com/should-not-win.png</logo>
          <icon>https://example.com/icon-wins.png</icon>
          <entry>
            <title>Entry</title>
            <link href="https://both.example.com/1"/>
            <id>1</id>
          </entry>
        </feed>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://both.example.com/feed")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.iconURL == URL(string: "https://example.com/icon-wins.png"))
    }

    @Test func feedIconURLNilWhenAbsent() throws {
        // Plain feed with no image element
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>No Icon</title>
            <link>https://example.com</link>
            <item>
              <title>Entry</title>
              <link>https://example.com/1</link>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.iconURL == nil)
    }

    // MARK: - HTML Stripping

    @Test func parseSummaryStripsHTML() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test</title>
            <item>
              <title>HTML Content</title>
              <link>https://example.com/1</link>
              <description>&lt;p&gt;This is &lt;strong&gt;bold&lt;/strong&gt; text.&lt;/p&gt;</description>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)
        let article = try #require(result.articles.first)

        #expect(article.summary == "This is bold text.")
    }

    // Moved from the removed RSSParserSummaryTests (B-078): end-to-end parse
    // through FeedKit with a named promo image before the real hero.
    @Test func parserSkipsCaschyPromoBannerWhenSelectingHeroImage() throws {
        // Reproduces the Caschy's Blog pattern: every <description> opens
        // with an inline Google-promo banner, followed by the real article
        // image. We expect the parser to skip the banner.
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Caschys Blog</title>
            <item>
              <title>Some article</title>
              <link>https://example.com/post</link>
              <guid>caschy-1</guid>
              <description>&lt;p&gt;&lt;img src="https://cdn.example.com/wp-content/uploads/2024/bevorzugte-quelle-google.png" /&gt;&lt;img src="https://cdn.example.com/wp-content/uploads/2024/hero.jpg" /&gt;Article body that is plenty long enough to survive the sanitised summary minimum length threshold.&lt;/p&gt;</description>
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let parser = RSSParser()
        let feed = try parser.parse(data: data, feedURL: URL(string: "https://example.com/feed.xml")!)
        let article = try #require(feed.articles.first)
        #expect(article.imageURL?.absoluteString == "https://cdn.example.com/wp-content/uploads/2024/hero.jpg")
    }
}
