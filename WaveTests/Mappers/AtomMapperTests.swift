import Testing
import Foundation
@testable import Wave

@MainActor
struct AtomMapperTests {
    private let adapter = FeedKitAdapter()
    private let feedURL = URL(string: "https://blog.example.com/feed")!

    // MARK: - Basic

    @Test func mapsBasicAtomFeed() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Atom Blog</title>
          <subtitle>Things and stuff</subtitle>
          <link rel="alternate" href="https://blog.example.com"/>
          <entry>
            <title>Atom Entry</title>
            <link rel="alternate" href="https://blog.example.com/1"/>
            <id>urn:uuid:atom-entry-1</id>
            <published>2024-01-15T10:00:00Z</published>
            <summary>Summary text</summary>
            <author><name>Atom Author</name></author>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(result.title == "Atom Blog")
        #expect(result.description == "Things and stuff")
        #expect(result.siteURL == URL(string: "https://blog.example.com"))

        let entry = try #require(result.articles.first)
        #expect(entry.title == "Atom Entry")
        #expect(entry.url == URL(string: "https://blog.example.com/1"))
        #expect(entry.guid == "urn:uuid:atom-entry-1")
        #expect(entry.author == "Atom Author")
        #expect(entry.summary == "Summary text")
    }

    // MARK: - Author kaskade

    @Test func fallsBackToEmailWhenAuthorNameMissing() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>Email Only</title>
            <link rel="alternate" href="https://example.com/1"/>
            <id>1</id>
            <author><email>writer@example.com</email></author>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let entry = try #require(result.articles.first)
        #expect(entry.author == "writer@example.com")
    }

    @Test func joinsMultipleAuthorsWithComma() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>Co-Authored</title>
            <link rel="alternate" href="https://example.com/1"/>
            <id>1</id>
            <author><name>Alice</name></author>
            <author><name>Bob</name></author>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let entry = try #require(result.articles.first)
        #expect(entry.author == "Alice, Bob")
    }

    // MARK: - Atom <content>

    @Test func treatsHtmlContentAsContentEncoded() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>HTML Content</title>
            <link rel="alternate" href="https://example.com/1"/>
            <id>1</id>
            <content type="html">&lt;p&gt;Body &lt;strong&gt;text&lt;/strong&gt;&lt;/p&gt;</content>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let entry = try #require(result.articles.first)

        let content = try #require(entry.contentEncoded)
        #expect(content.contains("<strong>text</strong>"))
    }

    @Test func textContentDoesNotPopulateContentEncoded() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>Plain Content</title>
            <link rel="alternate" href="https://example.com/1"/>
            <id>1</id>
            <content type="text">Plain body text only.</content>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let entry = try #require(result.articles.first)

        #expect(entry.contentEncoded == nil)
        // Plain content still feeds the summary fallback.
        #expect(entry.summary == "Plain body text only.")
    }

    // MARK: - Icon hierarchy

    @Test func atomIconWinsOverLogo() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Both</title>
          <link rel="alternate" href="https://both.example.com"/>
          <logo>https://example.com/should-not-win.png</logo>
          <icon>https://example.com/icon-wins.png</icon>
          <entry>
            <title>Entry</title>
            <link rel="alternate" href="https://both.example.com/1"/>
            <id>1</id>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        #expect(result.iconURL == URL(string: "https://example.com/icon-wins.png"))
    }

    @Test func atomLogoFallbackWhenIconMissing() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Logo Only</title>
          <link rel="alternate" href="https://logo.example.com"/>
          <logo>https://example.com/logo.png</logo>
          <entry>
            <title>Entry</title>
            <link rel="alternate" href="https://logo.example.com/1"/>
            <id>1</id>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        #expect(result.iconURL == URL(string: "https://example.com/logo.png"))
    }

    // MARK: - Link rel="alternate"

    @Test func prefersAlternateLinkOverSelfLink() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Test</title>
          <entry>
            <title>Multi-Link</title>
            <link rel="self" href="https://api.example.com/feed/1.xml"/>
            <link rel="alternate" href="https://blog.example.com/1"/>
            <id>1</id>
          </entry>
        </feed>
        """

        let result = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)
        let entry = try #require(result.articles.first)
        #expect(entry.url == URL(string: "https://blog.example.com/1"))
    }
}
