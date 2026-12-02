import Testing
import Foundation
@testable import Wave

/// B-035: feeds FeedKit gave up on although the documents are fine.
struct RDFFeedParsingTests {
    private let adapter = FeedKitAdapter()
    private let feedURL = URL(string: "https://example.com/feed")!

    /// Shape of Deutsche Welle and Slashdot: RSS 1.0 with `dc:date`.
    private let rdf = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:content="http://purl.org/rss/1.0/modules/content/">
         <channel rdf:about="https://example.com/feed">
          <title>Deutsche Welle</title>
          <link>https://www.dw.com/</link>
          <description>News &amp; analysis</description>
          <image rdf:resource="https://example.com/logo.png"/>
          <items><rdf:Seq><rdf:li rdf:resource="https://example.com/a-1"/></rdf:Seq></items>
         </channel>
         <image rdf:about="https://example.com/logo.png">
          <title>Logo title</title>
          <url>https://example.com/logo.png</url>
          <link>https://example.com/logo-link</link>
         </image>
         <item rdf:about="https://example.com/a-1?ref=rdf">
          <title>Poland on alert &amp; more</title>
          <link>https://example.com/a-1</link>
          <description>Poland was holding an emergency meeting after police received new information.</description>
          <dc:creator>Jane Doe</dc:creator>
          <dc:date>2026-10-11T10:48:00Z</dc:date>
         </item>
         <item rdf:about="https://example.com/a-2">
          <title><![CDATA[Breaking down nerve-cell scaffold]]></title>
          <link>https://example.com/a-2</link>
          <content:encoded><![CDATA[<p>Results could help researchers to develop painkillers that are safer.</p><img src="https://example.com/hero.jpg">]]></content:encoded>
          <dc:date>2026-10-09</dc:date>
         </item>
         <item rdf:about="https://example.com/a-3">
          <link>https://example.com/a-3</link>
         </item>
         <textinput rdf:about="https://example.com/search">
          <title>Search title</title>
          <link>https://example.com/search</link>
         </textinput>
        </rdf:RDF>
        """

    @Test func rdfFeedIsReadWithChannelAndItems() throws {
        let feed = try adapter.parse(data: Data(rdf.utf8), feedURL: feedURL)

        #expect(feed.title == "Deutsche Welle")
        #expect(feed.description == "News & analysis")
        #expect(feed.siteURL?.absoluteString == "https://www.dw.com/")
        #expect(feed.iconURL?.absoluteString == "https://example.com/logo.png")
        // The item without a title is dropped, like in the RSS 2.0 path.
        #expect(feed.articles.map(\.title) == ["Poland on alert & more", "Breaking down nerve-cell scaffold"])
    }

    @Test func rdfItemFieldsAreMapped() throws {
        let feed = try adapter.parse(data: Data(rdf.utf8), feedURL: feedURL)
        let first = try #require(feed.articles.first)
        let second = try #require(feed.articles.last)

        #expect(first.guid == "https://example.com/a-1?ref=rdf")
        #expect(first.url.absoluteString == "https://example.com/a-1")
        #expect(first.author == "Jane Doe")
        #expect(first.publishedAt == Date(timeIntervalSince1970: 1_791_715_680))
        #expect(first.summary?.hasPrefix("Poland was holding") == true)

        #expect(second.contentEncoded?.contains("painkillers") == true)
        #expect(second.summary?.contains("painkillers") == true)
        #expect(second.imageURL?.absoluteString == "https://example.com/hero.jpg")
    }

    @Test func dateWithoutTimeIsUnderstood() {
        #expect(RDFFeedParser.parseDate("2026-10-09") != nil)
        #expect(RDFFeedParser.parseDate("2026-10-11T10:48:00.250+02:00") != nil)
        #expect(RDFFeedParser.parseDate("yesterday") == nil)
    }

    /// Shape of The Atlantic: the root element starts after FeedKit's
    /// 128-byte detection window.
    @Test func atomFeedBehindALongStylesheetLineIsRead() throws {
        let atom = """
            <?xml version="1.0" encoding="utf-8"?>
            <?xml-stylesheet type="text/xsl" href="/static/theatlantic/syndication/feeds/atom-to-html.e8fb83e50eaf.xsl" ?><feed xml:lang="en-us" xmlns="http://www.w3.org/2005/Atom"><title>The Atlantic</title><link href="https://www.theatlantic.com/" rel="alternate"></link><id>https://www.theatlantic.com/</id><updated>2026-10-10T17:45:24-04:00</updated><entry><id>tag:theatlantic.com,2026:1</id><title>An Article</title><link href="https://www.theatlantic.com/a/1/" rel="alternate"></link><updated>2026-10-10T17:45:24-04:00</updated><summary>Short summary of the article.</summary></entry></feed>
            """
        let feed = try adapter.parse(data: Data(atom.utf8), feedURL: feedURL)

        #expect(feed.title == "The Atlantic")
        #expect(feed.articles.map(\.title) == ["An Article"])
    }

    @Test func rssFeedBehindALongCommentIsRead() throws {
        let rss = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!-- \(String(repeating: "generated by a very chatty publishing system ", count: 6)) <rdf:RDF> -->
            <rss version="2.0"><channel><title>Late Root</title><item><title>Article</title><link>https://example.com/1</link></item></channel></rss>
            """
        let feed = try adapter.parse(data: Data(rss.utf8), feedURL: feedURL)

        #expect(feed.title == "Late Root")
        #expect(feed.articles.count == 1)
    }

    /// Same feed as `rdf`, written with other prefixes for every namespace.
    @Test func rdfFeedWithOtherPrefixesGivesTheSameResult() throws {
        let prefixed = """
            <?xml version="1.0" encoding="UTF-8"?>
            <r:RDF xmlns:r="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns:rss="http://purl.org/rss/1.0/" xmlns:d="http://purl.org/dc/elements/1.1/" xmlns:c="http://purl.org/rss/1.0/modules/content/">
             <rss:channel r:about="https://example.com/feed">
              <rss:title>Deutsche Welle</rss:title>
              <rss:link>https://www.dw.com/</rss:link>
             </rss:channel>
             <rss:item r:about="https://example.com/a-1?ref=rdf">
              <rss:title>Poland on alert</rss:title>
              <rss:link>https://example.com/a-1</rss:link>
              <c:encoded><![CDATA[<p>Body of the article with enough words in it.</p>]]></c:encoded>
              <d:creator>Jane Doe</d:creator>
              <d:date>2026-10-11T10:48:00Z</d:date>
             </rss:item>
            </r:RDF>
            """
        let feed = try adapter.parse(data: Data(prefixed.utf8), feedURL: feedURL)
        let article = try #require(feed.articles.first)

        #expect(feed.title == "Deutsche Welle")
        #expect(feed.articles.count == 1)
        #expect(article.guid == "https://example.com/a-1?ref=rdf")
        #expect(article.author == "Jane Doe")
        #expect(article.publishedAt == Date(timeIntervalSince1970: 1_791_715_680))
        #expect(article.contentEncoded?.contains("Body of the article") == true)
    }

    @Test func rdfDocumentWithoutAChannelIsNotAFeed() {
        let rdfOnly = """
            <?xml version="1.0" encoding="UTF-8"?>
            <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns:foaf="http://xmlns.com/foaf/0.1/">
             <foaf:Person rdf:about="https://example.com/me"><foaf:name>\(String(repeating: "Someone ", count: 20))</foaf:name></foaf:Person>
            </rdf:RDF>
            """
        #expect(throws: RSSError.self) {
            try adapter.parse(data: Data(rdfOnly.utf8), feedURL: feedURL)
        }
    }

    @Test func rdfFeedWithAnEmptyChannelIsStillAFeed() throws {
        let empty = """
            <?xml version="1.0" encoding="UTF-8"?>
            <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/">
             <channel rdf:about="https://example.com/feed"><title>Quiet Feed</title><link>https://example.com/</link><description>Nothing published yet in this feed.</description></channel>
            </rdf:RDF>
            """
        let feed = try adapter.parse(data: Data(empty.utf8), feedURL: feedURL)

        #expect(feed.title == "Quiet Feed")
        #expect(feed.articles.isEmpty)
    }

    /// Tag-like text before the real root must not turn a web page into a
    /// feed: subscribing relies on the failure to start autodiscovery.
    @Test(arguments: [
        "<?probe <rdf:RDF ?><html><head><title>Page</title></head><body>PAD</body></html>",
        "<!-- <rss version=\"2.0\"> --><html><head><title>Page</title></head><body>PAD</body></html>",
        "<!DOCTYPE html [ <!-- <feed xmlns=\"http://www.w3.org/2005/Atom\"> --> ]><html><head><title>Page</title></head><body>PAD</body></html>"
    ])
    func tagLikeTextBeforeTheRootIsNotTheRoot(_ page: String) {
        let html = page.replacing("PAD", with: String(repeating: "x", count: 200))
        #expect(XMLRootElement.find(in: Data(html.utf8))?.localName == "html")
        #expect(throws: RSSError.self) {
            try adapter.parse(data: Data(html.utf8), feedURL: feedURL)
        }
    }

    @Test func htmlPageStillFailsSoAutodiscoveryCanRun() {
        let html = "<!DOCTYPE html><html><head><title>Not a feed</title></head><body>\(String(repeating: "x", count: 200))</body></html>"
        #expect(throws: RSSError.self) {
            try adapter.parse(data: Data(html.utf8), feedURL: feedURL)
        }
    }
}
