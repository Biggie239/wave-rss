import Testing
import Foundation
@testable import Wave

/// Pins B-016: CPU parse/extract hop off Main via `@concurrent`,
/// returning the same Sendable DTOs as the synchronous APIs.
/// These tests lock behavioral parity, not isolation: the hop is
/// enforced by `@concurrent` plus Swift 6.2 caller-actor rules, not
/// by an executor probe here.
@MainActor
struct OffMainContentWorkTests {

    @Test func parseOffMainMatchesSynchronousParse() async throws {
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
            </item>
          </channel>
        </rss>
        """
        let data = Data(xml.utf8)
        let feedURL = URL(string: "https://example.com/feed.xml")!
        let parser = RSSParser()

        let onCaller = try parser.parse(data: data, feedURL: feedURL)
        let offMain = try await parser.parseOffMain(data: data, feedURL: feedURL)

        #expect(offMain.title == onCaller.title)
        #expect(offMain.articles.count == onCaller.articles.count)
        #expect(offMain.articles.first?.guid == "guid-1")
        #expect(offMain.articles.first?.title == "Article One")
    }

    @Test func extractOffMainMatchesExtractBestResult() async throws {
        let html = """
        <html><body>
        <article>
            <h1>A real article title</h1>
            <p>First paragraph with enough text that extraction treats this as a body.</p>
            <p>Second paragraph continues the story so SwiftSoup scoring has more than a headline.</p>
            <p>Third paragraph adds another block of readable prose for the confidence metrics.</p>
            <p>Fourth paragraph finishes the minimum paragraph count used by the full-text heuristic.</p>
        </article>
        </body></html>
        """
        let sourceURL = URL(string: "https://example.com/article")!
        let extractor = ArticleExtractor()
        let onCaller = extractor.extractBestResult(
            from: html,
            sourceURL: sourceURL,
            articleTitle: "A real article title"
        )
        let offMain = try await ArticleExtractor.extractOffMain(
            .init(
                html: html,
                sourceURL: sourceURL,
                feedContentEncoded: nil,
                feedSummary: nil,
                articleTitle: "A real article title",
                extractHighResImage: false
            )
        )

        #expect(offMain.result.content == onCaller.content)
        #expect(offMain.result.contentBlocks.count == onCaller.contentBlocks.count)
        #expect(offMain.result.error == onCaller.error)
        #expect(offMain.highResImage == nil)
        #expect(offMain.readingMinutes == extractor.calculateReadingTime(onCaller.content))
    }
}
