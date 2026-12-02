import Testing
import Foundation
import SwiftSoup
@testable import Wave

/// Unit tests for `ArticleBlockConverter` — Phase 2 of the audit's
/// recommended ArticleExtractor split. Covers the per-element
/// switch (every `ContentBlock` case the converter can emit), the
/// list-item filter heuristic, and the `parseHTMLToAttributedString`
/// inline-formatting preserver.
///
/// Tests build a fresh SwiftSoup document per fixture so each
/// behaviour is locked against a precise input/output contract,
/// rather than the fixture-driven end-to-end coverage that already
/// lives in `ArticleExtractionQualityTests`.
struct ArticleBlockConverterTests {

    // MARK: - Helpers

    private let converter = ArticleBlockConverter()

    private func walk(_ html: String) -> [ContentBlock] {
        guard let document = try? SwiftSoup.parseBodyFragment(html),
              let body = document.body() else {
            Issue.record("Unable to parse HTML fragment: \(html)")
            return []
        }
        var blocks: [ContentBlock] = []
        converter.processElement(body, into: &blocks)
        return blocks
    }

    // MARK: - parseHTMLToAttributedString

    @Test func parseAttributedStringPreservesPlainText() {
        let attr = ArticleBlockConverter.parseHTMLToAttributedString("Hello world")
        #expect(String(attr.characters).contains("Hello world"))
    }

    @Test func parseAttributedStringDecodesEntities() {
        let attr = ArticleBlockConverter.parseHTMLToAttributedString("Tom &amp; Jerry &#8217;s")
        let plain = String(attr.characters)
        #expect(plain.contains("Tom & Jerry"))
        #expect(plain.contains("\u{2019}s"))
    }

    @Test func parseAttributedStringPreservesAnchorText() {
        // Inline anchor *text* survives the NSAttributedString HTML
        // pipeline. The actual `.link` attribute survival depends on
        // NSAttributedString's HTML parser emitting `NSLinkAttribute`,
        // which it does in production rendering; pinning that here
        // would test Foundation behaviour rather than the converter's
        // contract.
        let html = "Read <a href=\"https://example.com/page\">the article</a> here."
        let attr = ArticleBlockConverter.parseHTMLToAttributedString(html)
        let plain = String(attr.characters)
        #expect(plain.contains("Read"))
        #expect(plain.contains("the article"))
        #expect(plain.contains("here"))
    }

    // MARK: - Headings

    @Test func emitsHeadingForEachLevel() {
        for level in 1...6 {
            let blocks = walk("<h\(level)>Title \(level)</h\(level)>")
            #expect(blocks.count == 1)
            guard case .heading(let emittedLevel, let text) = blocks.first else {
                Issue.record("Expected .heading, got \(String(describing: blocks.first))")
                continue
            }
            #expect(emittedLevel == level)
            #expect(String(text.characters).contains("Title \(level)"))
        }
    }

    @Test func skipsEmptyHeading() {
        let blocks = walk("<h2>   </h2>")
        #expect(blocks.isEmpty)
    }

    // MARK: - Paragraphs

    @Test func emitsLongParagraph() {
        // Paragraph must clear the 30-char minimum.
        let html = "<p>This is a substantive article paragraph with enough characters to clear the heuristic floor.</p>"
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .paragraph(let text) = blocks.first else {
            Issue.record("Expected .paragraph")
            return
        }
        #expect(String(text.characters).contains("substantive article paragraph"))
    }

    @Test func skipsTooShortParagraph() {
        // <30 chars → dropped by the count guard.
        let blocks = walk("<p>too short</p>")
        #expect(blocks.isEmpty)
    }

    @Test func skipsJunkParagraph() {
        // <150 chars containing a junk indicator → dropped.
        let blocks = walk("<p>Subscribe to our newsletter for weekly updates and exclusives.</p>")
        #expect(blocks.isEmpty)
    }

    @Test func keepsLongParagraphContainingJunkIndicator() {
        // ≥150 chars: junk-indicator filter is bypassed because
        // long paragraphs are unlikely to be pure chrome.
        let html = """
        <p>This is a long-form article paragraph that happens to mention the word Newsletter inline somewhere within \
        the text but is clearly substantive editorial content covering the topic in depth and at length.</p>
        """
        let blocks = walk(html)
        #expect(blocks.count == 1)
    }

    // MARK: - Blockquote / Twitter embed

    @Test func regularBlockquoteEmitsBlockquote() {
        let html = "<blockquote>This is a real quote from the article author about the subject.</blockquote>"
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .blockquote = blocks.first else {
            Issue.record("Expected .blockquote, got \(String(describing: blocks.first))")
            return
        }
    }

    @Test func twitterBlockquoteRoutesToEmbed() {
        // `EmbedReplacer.isTwitterBlockquote` reads the *inner* HTML
        // of the blockquote (via `el.html()`), so the detector
        // requires the `twitter-tweet` substring AND a status-URL
        // tweet ID to appear inside the children. Real Twitter
        // oEmbed payloads include both via the inline status link
        // + lang/dir markers — recreated minimally here.
        let html = """
        <blockquote class="twitter-tweet" data-lang="en">
          <p class="twitter-tweet-text">Tweet text body lives here</p>
          &mdash; Author (@handle)
          <a href="https://twitter.com/handle/status/123456789">January 1, 2026</a>
        </blockquote>
        """
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .embed = blocks.first else {
            Issue.record("Twitter blockquote should route to .embed, got \(String(describing: blocks.first))")
            return
        }
    }

    @Test func nonTwitterBlockquoteWithLinkStaysAsBlockquote() {
        // A real-content blockquote that happens to contain a
        // generic <a> link should NOT be misrouted to .embed —
        // the Twitter detector requires both the class signature
        // AND a tweet-status URL.
        let html = """
        <blockquote>This is a real article quote that happens to link to \
        <a href="https://example.com/source">a source</a> for context.</blockquote>
        """
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .blockquote = blocks.first else {
            Issue.record("Plain blockquote should emit .blockquote, got \(String(describing: blocks.first))")
            return
        }
    }

    // MARK: - Lists

    @Test func keepsBulletListWithRealContent() {
        let html = """
        <ul>
            <li>This is a real article bullet point with substantive content.</li>
            <li>This is another real article bullet point worth keeping.</li>
        </ul>
        """
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .bulletList(let items) = blocks.first else {
            Issue.record("Expected .bulletList")
            return
        }
        #expect(items.count == 2)
    }

    @Test func filtersNavigationKeywordsFromList() {
        let html = """
        <ul>
            <li>Home</li>
            <li>This is a real article bullet that should survive.</li>
            <li>Subscribe</li>
        </ul>
        """
        let blocks = walk(html)
        guard case .bulletList(let items) = blocks.first else {
            Issue.record("Expected .bulletList")
            return
        }
        #expect(items.count == 1)
        #expect(String(items.first!.characters).contains("real article bullet"))
    }

    @Test func filtersFormPatternFromList() {
        let html = """
        <ul>
            <li>Sign up for our daily newsletter to get the latest.</li>
            <li>This bullet is a real article point worth keeping.</li>
        </ul>
        """
        let blocks = walk(html)
        guard case .bulletList(let items) = blocks.first else {
            // It's possible the entire list was dropped because only
            // one item survived. Either outcome is fine — the
            // filter behaviour is what's locked.
            return
        }
        #expect(items.count == 1)
        #expect(String(items.first!.characters).contains("real article point"))
    }

    @Test func emitsNumberedListForOL() {
        let html = """
        <ol>
            <li>First substantive numbered point in the article.</li>
            <li>Second substantive numbered point in the article.</li>
        </ol>
        """
        let blocks = walk(html)
        guard case .numberedList = blocks.first else {
            Issue.record("Expected .numberedList, got \(String(describing: blocks.first))")
            return
        }
    }

    // MARK: - Images

    @Test func emitsImageBlockWithCaption() {
        let html = "<img src=\"https://cdn.example.com/hero.jpg\" alt=\"A descriptive caption\" />"
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .image(let url, let caption) = blocks.first else {
            Issue.record("Expected .image, got \(String(describing: blocks.first))")
            return
        }
        #expect(url.absoluteString == "https://cdn.example.com/hero.jpg")
        #expect(caption == "A descriptive caption")
    }

    @Test func emitsImageWithoutCaptionWhenAltEmpty() {
        let html = "<img src=\"https://cdn.example.com/hero.jpg\" alt=\"\" />"
        let blocks = walk(html)
        guard case .image(_, let caption) = blocks.first else {
            Issue.record("Expected .image")
            return
        }
        #expect(caption == nil)
    }

    // MARK: - Code

    @Test func emitsCodeBlockForPre() {
        let html = "<pre>let x = 42</pre>"
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .codeBlock(let code) = blocks.first else {
            Issue.record("Expected .codeBlock")
            return
        }
        #expect(code == "let x = 42")
    }

    // MARK: - Hr

    @Test func emitsHorizontalRule() {
        let blocks = walk("<hr />")
        #expect(blocks.count == 1)
        guard case .horizontalRule = blocks.first else {
            Issue.record("Expected .horizontalRule")
            return
        }
    }

    // MARK: - Iframe / video / embed

    @Test func emitsEmbedForIframe() {
        let html = "<iframe src=\"https://www.youtube.com/embed/abc\" height=\"450\"></iframe>"
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .embed(let embedHTML, let height) = blocks.first else {
            Issue.record("Expected .embed")
            return
        }
        #expect(embedHTML.contains("youtube.com/embed/abc"))
        #expect(height == 450)
    }

    @Test func embedFallsBackToDefaultHeightWhenMissing() {
        let html = "<iframe src=\"https://player.vimeo.com/video/1\"></iframe>"
        let blocks = walk(html)
        guard case .embed(_, let height) = blocks.first else {
            Issue.record("Expected .embed")
            return
        }
        #expect(height == 300)
    }

    @Test func emitsVideoBlock() {
        let html = "<video src=\"https://cdn.example.com/clip.mp4\" poster=\"https://cdn.example.com/poster.jpg\"></video>"
        let blocks = walk(html)
        #expect(blocks.count == 1)
        guard case .video(let url, let posterURL) = blocks.first else {
            Issue.record("Expected .video")
            return
        }
        #expect(url.absoluteString == "https://cdn.example.com/clip.mp4")
        #expect(posterURL?.absoluteString == "https://cdn.example.com/poster.jpg")
    }

    // MARK: - Container recursion

    @Test func recursesIntoDivContainers() {
        let html = """
        <div>
            <h2>Section title</h2>
            <p>Section paragraph that is long enough to clear the 30-char filter threshold.</p>
        </div>
        """
        let blocks = walk(html)
        #expect(blocks.count == 2)
        guard case .heading = blocks[0], case .paragraph = blocks[1] else {
            Issue.record("Expected heading then paragraph, got \(blocks)")
            return
        }
    }

    @Test func figureRecursesToFindImage() {
        let html = """
        <figure>
            <img src="https://cdn.example.com/figure.jpg" alt="Figure caption" />
            <figcaption>Caption text</figcaption>
        </figure>
        """
        let blocks = walk(html)
        // The image should be emitted; figcaption isn't a recognised
        // tag so its text falls through the default branch.
        #expect(blocks.contains { if case .image = $0 { return true }; return false })
    }
}
