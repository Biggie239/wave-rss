import Testing
import Foundation
@testable import Wave

/// B-036: feeds that were refused over details of an otherwise fine document.
struct FeedDateRepairTests {
    private let adapter = FeedKitAdapter()
    private let feedURL = URL(string: "https://example.com/feed")!

    private func rss(pubDate: String, prefix: String = "") -> Data {
        Data("""
            \(prefix)<?xml version="1.0" encoding="utf-8" ?>
            <rss version='2.0'><channel><title>SkySports | News</title><link>https://www.skysports.com</link>
            <lastBuildDate>\(pubDate)</lastBuildDate>
            <item><title>Late winner</title><link>https://example.com/1</link><pubDate>\(pubDate)</pubDate></item>
            </channel></rss>
            """.utf8)
    }

    @Test func britishSummerTimeIsUnderstood() throws {
        let feed = try adapter.parse(data: rss(pubDate: "Sun, 11 Oct 2026 12:25:00 BST"), feedURL: feedURL)
        let article = try #require(feed.articles.first)

        // 12:25 BST is 11:25 UTC.
        #expect(article.publishedAt == Date(timeIntervalSince1970: 1_791_717_900))
    }

    @Test(arguments: [
        ("Sun, 11 Oct 2026 13:25:00 CEST", 1_791_717_900.0),
        ("Sun, 11 Oct 2026 12:25:00 MEZ", 1_791_717_900.0),
        ("11 Oct 2026 11:25:00 UT", 1_791_717_900.0),
        ("Sun, 11 Oct 2026 11:25 +0000", 1_791_717_900.0),
        ("2026-10-11T11:25:00Z", 1_791_717_900.0),
        ("2026-10-11", 1_791_676_800.0)
    ])
    func commonDateShapesAreUnderstood(_ text: String, _ expected: TimeInterval) {
        #expect(FeedDateRepair.parse(text) == Date(timeIntervalSince1970: expected))
    }

    @Test func nonsenseIsNotADate() {
        #expect(FeedDateRepair.parse("not-a-date") == nil)
        #expect(FeedDateRepair.parse("Sun, 11 Oct 2026 12:25:00 XYZ") == nil)
        #expect(FeedDateRepair.parse("") == nil)
    }

    @Test func documentWithoutDatesNeedsNoRepair() {
        let xml = Data("<rss version=\"2.0\"><channel><title>T</title></channel></rss>".utf8)
        #expect(FeedDateRepair.repairing(xml) == nil)
    }

    @Test func otherErrorsAreNotHiddenByTheRetry() {
        let broken = Data("<rss version=\"2.0\"><channel><title>Unclosed<pubDate>not-a-date</pubDate></channel>".utf8)
        #expect(throws: RSSError.self) {
            try adapter.parse(data: broken, feedURL: feedURL)
        }
    }

    @Test func atomFeedWithAnUnreadableDateIsKept() throws {
        let atom = Data("""
            <?xml version="1.0" encoding="utf-8"?>
            <feed xmlns="http://www.w3.org/2005/Atom"><title>Atom</title><id>urn:feed</id><updated>yesterday-ish</updated>
            <entry><id>urn:1</id><title>Entry</title><link href="https://example.com/1" rel="alternate"/><updated>11 Oct 2026 11:25:00 UT</updated></entry>
            </feed>
            """.utf8)
        let feed = try adapter.parse(data: atom, feedURL: feedURL)

        #expect(feed.articles.map(\.title) == ["Entry"])
        #expect(feed.articles.first?.publishedAt == Date(timeIntervalSince1970: 1_791_717_900))
    }

    @Test func articleContentThatLooksLikeADateElementIsLeftAlone() throws {
        let xml = Data("""
            <?xml version="1.0" encoding="utf-8"?>
            <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel><title>T</title>
            <item><title>Markup lesson</title><link>https://example.com/1</link><pubDate>not-a-date</pubDate>
            <description><![CDATA[Example: <updated>do not delete this text</updated> stays in the summary of the article.]]></description>
            <content:encoded><![CDATA[<p>Body with <published>keep me too</published> inside.</p>]]></content:encoded>
            </item></channel></rss>
            """.utf8)
        let before = Date()
        let feed = try adapter.parse(data: xml, feedURL: feedURL)
        let article = try #require(feed.articles.first)

        #expect(article.publishedAt >= before)
        #expect(article.summary?.contains("do not delete this text") == true)
        #expect(article.contentEncoded?.contains("<published>keep me too</published>") == true)
    }

    @Test(arguments: [
        "<pubDate><![CDATA[not-a-date]]></pubDate>",
        "<pubDate xml:lang=\"en\">not-a-date</pubDate>",
        "<pubDate>not &amp; a date</pubDate>"
    ])
    func unreadableDateInOtherXMLSpellingsStillKeepsTheFeed(_ element: String) throws {
        let xml = Data("<rss version=\"2.0\"><channel><title>T</title><item><title>A</title><link>https://example.com/1</link>\(element)</item></channel></rss>".utf8)
        let before = Date()
        let feed = try adapter.parse(data: xml, feedURL: feedURL)

        #expect(feed.articles.count == 1)
        #expect(try #require(feed.articles.first).publishedAt >= before)
    }

    @Test func readableDateInCDATAWithAttributesIsKept() throws {
        let xml = Data("<rss version=\"2.0\"><channel><title>T</title><item><title>A</title><link>https://example.com/1</link><pubDate xml:lang=\"en\"><![CDATA[Sun, 11 Oct 2026 12:25:00 BST]]></pubDate></item></channel></rss>".utf8)
        let feed = try adapter.parse(data: xml, feedURL: feedURL)

        #expect(feed.articles.first?.publishedAt == Date(timeIntervalSince1970: 1_791_717_900))
    }

    @Test func dateNamedElementOutsideTheFeedFieldsIsNotRewritten() throws {
        let xml = "<rss version=\"2.0\"><channel><title>T</title><item><title>A</title><link>https://example.com/1</link><pubDate>not-a-date</pubDate><custom><updated>whenever</updated></custom></item></channel></rss>"
        let repaired = String(decoding: try #require(FeedDateRepair.repairing(Data(xml.utf8))), as: UTF8.self)

        #expect(!repaired.contains("not-a-date"))
        #expect(repaired.contains("<custom><updated>whenever</updated></custom>"))
    }

    /// An Atom entry may carry a whole XML document as content. Its dates
    /// are article content, readable or not.
    @Test func datesInsideEmbeddedXMLContentAreNotRewritten() throws {
        let embedded = "<content type=\"application/xml\"><feed xmlns=\"http://www.w3.org/2005/Atom\"><title>Embedded feed example</title><id>urn:embedded</id><updated>keep this article content</updated><entry><id>urn:inner</id><published>11 Oct 2026 11:25:00 UT</published></entry></feed></content>"
        let xml = "<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>Outer</title><id>urn:feed</id><updated>not-a-date</updated><entry><id>urn:1</id><title>Entry</title><link href=\"https://example.com/1\" rel=\"alternate\"/><updated>11 Oct 2026 11:25:00 UT</updated>\(embedded)<source><id>urn:src</id><updated>11 Oct 2026 11:25:00 UT</updated></source></entry></feed>"
        let repaired = String(decoding: try #require(FeedDateRepair.repairing(Data(xml.utf8))), as: UTF8.self)

        #expect(repaired.contains(embedded))
        #expect(!repaired.contains("not-a-date"))
        // The entry's own date and its source's date are real feed dates.
        #expect(repaired.contains("<entry><id>urn:1</id><title>Entry</title><link href=\"https://example.com/1\" rel=\"alternate\"/><updated>2026-10-11T11:25:00Z</updated>"))
        #expect(repaired.contains("<source><id>urn:src</id><updated>2026-10-11T11:25:00Z</updated></source>"))
    }

    @Test func rssChannelAndItemDatesAreBothRepaired() throws {
        let repaired = String(decoding: try #require(FeedDateRepair.repairing(rss(pubDate: "Sun, 11 Oct 2026 12:25:00 BST"))), as: UTF8.self)

        #expect(repaired.contains("<lastBuildDate>Sun, 11 Oct 2026 11:25:00 GMT</lastBuildDate>"))
        #expect(repaired.contains("<pubDate>Sun, 11 Oct 2026 11:25:00 GMT</pubDate>"))
    }

    /// Shape of Dezeen: blank lines before the XML declaration.
    @Test func leadingWhitespaceBeforeTheDeclarationIsIgnored() throws {
        let feed = try adapter.parse(
            data: rss(pubDate: "Sun, 11 Oct 2026 11:25:00 +0000", prefix: "\n \r\n\t"),
            feedURL: feedURL
        )

        #expect(feed.title == "SkySports | News")
        #expect(feed.articles.count == 1)
    }
}
