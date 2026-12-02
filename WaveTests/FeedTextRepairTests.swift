import Testing
import Foundation
@testable import Wave

/// B-055: feeds FeedKit refuses over a small flaw in an otherwise readable document.
struct FeedTextRepairTests {
    private let adapter = FeedKitAdapter()
    private let feedURL = URL(string: "https://example.com/feed")!

    /// Shape of El HuffPost: `type` on every `<description>`, empty on some
    /// items, and an escaped CDATA wrapper inside the others.
    private let attributedDescription = """
        <rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
         <channel>
          <title><![CDATA[ El HuffPost ]]></title>
          <link>https://example.com/</link>
          <description><![CDATA[ Noticias ]]></description>
          <atom:link href="https://example.com/feed" rel="self"/>
          <item>
           <title><![CDATA[ Un titular ]]></title>
           <description type="html">&lt;![CDATA[&lt;p&gt;Los espectadores &lt;b&gt;tendrán&lt;/b&gt; que resintonizar.&lt;/p&gt;]]&gt;</description>
           <link>https://example.com/a-1</link>
           <guid isPermaLink="false">350903</guid>
           <pubDate>Sat, 31 Oct 2026 09:16:57 +0100</pubDate>
          </item>
          <item>
           <title>Sin entradilla</title>
           <description type="html"></description>
           <link>https://example.com/a-2</link>
          </item>
         </channel>
        </rss>
        """

    @Test func feedWithAttributeOnDescriptionIsRead() throws {
        let feed = try adapter.parse(data: Data(attributedDescription.utf8), feedURL: feedURL)

        #expect(feed.title == "El HuffPost")
        #expect(feed.articles.map(\.title) == ["Un titular", "Sin entradilla"])
        #expect(feed.articles.last?.summary == nil)
    }

    @Test func escapedCDATAWrapperDoesNotReachTheSummary() throws {
        let feed = try adapter.parse(data: Data(attributedDescription.utf8), feedURL: feedURL)

        #expect(feed.articles.first?.summary == "Los espectadores tendrán que resintonizar.")
    }

    @Test func attributeAndUnreadableDateAreRepairedTogether() throws {
        let xml = attributedDescription.replacingOccurrences(
            of: "Sat, 31 Oct 2026 09:16:57 +0100",
            with: "Sat, 31 Oct 2026 09:16:57 BST"
        )

        let feed = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(feed.articles.count == 2)
    }

    @Test func doublyEscapedTagsDoNotReachTheSummary() throws {
        let xml = """
            <rss version="2.0"><channel><title>AV Club</title><item>
             <title>Un titular</title>
             <link>https://example.com/a-1</link>
             <description>&amp;lt;i&amp;gt;Big Little Lies&amp;lt;/i&amp;gt; starts season 3</description>
            </item></channel></rss>
            """

        let feed = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(feed.articles.first?.summary == "Big Little Lies starts season 3")
    }

    @Test func removesAttributesOnlyFromTextElements() throws {
        let repaired = try #require(FeedTextRepair.repairing(Data("""
            <rss xmlns="https://example.com/ns"><channel>
             <description type="html" lang="es">Texto</description>
             <title type="plain">Título</title>
             <link href="https://example.com/self"/>
             <guid isPermaLink="false">1</guid>
             <media:title type="plain">Medio</media:title>
            </channel></rss>
            """.utf8)))

        let xml = String(decoding: repaired, as: UTF8.self)
        #expect(xml.contains("<description>Texto</description>"))
        #expect(xml.contains("<title>Título</title>"))
        #expect(xml.contains("<link href=\"https://example.com/self\"/>"))
        #expect(xml.contains("<guid isPermaLink=\"false\">1</guid>"))
        #expect(xml.contains("<media:title type=\"plain\">Medio</media:title>"))
    }

    @Test func contentInsideCDATAIsLeftAlone() throws {
        let article = "<![CDATA[<description type=\"html\">Ejemplo</description>]]>"
        let xml = "<rss><channel><description type=\"html\">Texto</description><item><description>\(article)</description></item></channel></rss>"

        let repaired = try #require(FeedTextRepair.repairing(Data(xml.utf8)))

        #expect(String(decoding: repaired, as: UTF8.self).contains(article))
    }

    /// Shape of ScienceDaily: a stray comment end behind the document.
    @Test func textBehindTheRootElementIsIgnored() throws {
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <rss version="2.0"><channel><title>ScienceDaily</title><item>
             <title>Un titular</title>
             <link>https://example.com/a-1</link>
            </item></channel></rss>
            <!-- cached Fri, 30 Oct 2026 08:13:25 EDT --> -->
            """

        let feed = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(feed.articles.count == 1)
    }

    @Test func selfClosingDescriptionWithAttributeIsRead() throws {
        let xml = """
            <rss version="2.0"><channel><title>Feed</title><item>
             <title>Un titular</title>
             <description type="html"/>
             <link>https://example.com/a-1</link>
            </item></channel></rss>
            """

        let feed = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(feed.articles.map(\.title) == ["Un titular"])
    }

    @Test func angleBracketInsideAnAttributeValueStaysInTheAttribute() throws {
        let repaired = try #require(FeedTextRepair.repairing(Data("""
            <rss><channel><description title="a > b">Texto</description></channel></rss>
            """.utf8)))

        #expect(String(decoding: repaired, as: UTF8.self).contains("<description>Texto</description>"))
    }

    @Test func rootEndInsideATrailingCommentDoesNotCountAsTheEnd() throws {
        let xml = """
            <rss version="2.0"><channel><title>Feed</title><item>
             <title>Un titular</title>
             <description type="html"></description>
             <link>https://example.com/a-1</link>
            </item></channel></rss>
            <!-- example </rss> --> -->
            """

        let feed = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(feed.articles.map(\.title) == ["Un titular"])
    }

    @Test(arguments: [
        ("Use &amp;lt;Button&amp;gt; to continue", "Use <Button> to continue"),
        ("x &amp;lt; y and z &amp;gt; w", "x < y and z > w"),
        ("&amp;lt;p&amp;gt;Texto &amp;lt;a href=&amp;quot;https://example.com&amp;quot;&amp;gt;enlace&amp;lt;/a&amp;gt;&amp;lt;/p&amp;gt;", "Texto enlace")
    ])
    func secondPassRemovesOnlyHTML(description: String, expected: String) throws {
        let xml = """
            <rss version="2.0"><channel><title>Feed</title><item>
             <title>Un titular</title>
             <link>https://example.com/a-1</link>
             <description>\(description)</description>
            </item></channel></rss>
            """

        let feed = try adapter.parse(data: Data(xml.utf8), feedURL: feedURL)

        #expect(feed.articles.first?.summary == expected)
    }

    @Test func nothingToRepairReturnsNil() {
        #expect(FeedTextRepair.repairing(Data("<rss><channel><title>Feed</title></channel></rss>".utf8)) == nil)
        #expect(FeedTextRepair.repairing(Data([0xFF, 0xFE])) == nil)
    }
}
