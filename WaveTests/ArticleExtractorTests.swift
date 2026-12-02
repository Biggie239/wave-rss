import Testing
import Foundation
@testable import Wave

@MainActor
struct ArticleExtractorTests {
    @Test func extractBestResultReturnsBlocksAndLowConfidenceForListHeavyStructuredResult() {
        let html = """
        <html><body>
        <article>
            <ul>
                <li>Xbox Series X - 1 TB with a revised cooling design and bundled controller</li>
                <li>Xbox Series X console 1 TB with updated packaging and accessory bundle</li>
                <li>Xbox Series S - 512 GB in a discounted configuration with one game included</li>
                <li>Xbox Wireless Headset with USB-C charging and multi-device support</li>
            </ul>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.isEmpty == false)
        #expect(result.contentBlocks.isEmpty == false)
        #expect(result.confidenceReport?.tier == .low)
    }

    @Test func extractStructuredContentPreservesOrder() {
        let html = """
        <html><body>
        <h2>Section Title</h2>
        <p>This is the first paragraph with enough length to be included.</p>
        <ul>
            <li>First item</li>
            <li>Second item</li>
        </ul>
        <p>This is the second paragraph with enough length to be included.</p>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let blocks = extractor.extractStructuredContent(from: html)

        let types = blocks.map { block -> String in
            switch block {
            case .heading: return "heading"
            case .paragraph: return "paragraph"
            case .bulletList: return "bulletList"
            case .numberedList: return "numberedList"
            case .blockquote: return "blockquote"
            case .image: return "image"
            case .codeBlock: return "codeBlock"
            case .horizontalRule: return "horizontalRule"
            case .table: return "table"
            case .embed: return "embed"
            case .video: return "video"
            }
        }

        #expect(types == ["heading", "paragraph", "bulletList", "paragraph"])
    }

    @Test func extractStructuredContentPreservesSubstantiveParagraphWhenShortParagraphAlsoExists() {
        let html = """
        <html><body>
        <p>Hi</p>
        <p>This paragraph is long enough to be included in the output.</p>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let blocks = extractor.extractStructuredContent(from: html)

        #expect(blocks.isEmpty == false)
        let paragraphTexts = blocks.compactMap { block -> String? in
            if case .paragraph(let text) = block {
                return String(text.characters)
            }
            return nil
        }

        #expect(paragraphTexts.contains { $0.contains("long enough") })
    }

    @Test func extractStructuredContentFallbacksToPlainTextWhenNoBlocksFound() {
        let html = "No tags just raw text content."

        let extractor = ArticleExtractor()
        let blocks = extractor.extractStructuredContent(from: html)

        #expect(blocks.count == 1)
        if case .paragraph(let text) = blocks.first {
            #expect(String(text.characters).contains("raw text content"))
        } else {
            Issue.record("Expected a paragraph block")
        }
    }

    @Test func extractStructuredContentParsesListsAndFiltersNavItems() {
        let html = """
        <html><body>
        <ul>
            <li>Home</li>
            <li>Useful item</li>
        </ul>
        <ol>
            <li>First step</li>
            <li>Second step</li>
        </ol>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let blocks = extractor.extractStructuredContent(from: html)

        #expect(blocks.count == 2)

        if case .bulletList(let items) = blocks.first {
            #expect(items.count == 1)
            #expect(String(items[0].characters).contains("Useful item"))
        } else {
            Issue.record("Expected a bullet list block")
        }

        if case .numberedList(let items) = blocks.last {
            #expect(items.count == 2)
        } else {
            Issue.record("Expected a numbered list block")
        }
    }
}

// MARK: - ArticleExtractor Regression Tests (SwiftSoup migration)

@MainActor
struct ArticleExtractorRegressionTests {

    /// `<p>First.</p><p>Second.</p>` must NOT produce "First.Second" — SwiftSoup
    /// `.text()` must add whitespace between block-level siblings.
    @Test func extractContentPreservesSpacesBetweenElements() {
        // Wrap in <main> so the primary container selector picks it up
        // (a bare <body> with two <p>s is also fine — both go through SwiftSoup).
        let html = """
        <html><body>
        <main>
            <p>First.</p>
            <p>Second.</p>
        </main>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let content = extractor.extractContent(from: html)

        #expect(content.contains("First.Second") == false)
        #expect(content.contains("First."))
        #expect(content.contains("Second."))
    }

    /// HTML named entities like `&eacute;` must be decoded to their literal characters.
    @Test func extractContentDecodesEntities() {
        let html = """
        <html><body>
        <article>
            <p>Caf&eacute; au lait &amp; cr&egrave;me br&ucirc;l&eacute;e are wonderful French treats.</p>
            <p>These desserts have been enjoyed for centuries in fine French restaurants worldwide.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let content = extractor.extractContent(from: html)

        #expect(content.contains("Café"))
        #expect(content.contains("crème"))
        #expect(content.contains("brûlée"))
        #expect(content.contains("&"))
        #expect(content.contains("&eacute;") == false)
    }

    /// SwiftSoup CSS selectors must find a `<div class="post-content">` container
    /// even when the page has no `<article>` / `<main>` element.
    @Test func fallbackContainerSelectionWithSwiftSoup() {
        let html = """
        <html><body>
        <div class="header">Site Title — Tech News</div>
        <div class="post-content">
            <p>This is the main story body. It has enough words to clear the 200-character primary extraction threshold easily, ensuring this container is selected and returned by the extraction pipeline.</p>
            <p>A second paragraph adds more substance so we comfortably pass the minimum content length filter that the SwiftSoup-based extractor enforces on candidate containers.</p>
        </div>
        <div class="sidebar">
            <p>Recommended for you</p>
            <p>Subscribe now</p>
        </div>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let content = extractor.extractContent(from: html)

        #expect(content.contains("main story body"))
        #expect(content.contains("Recommended for you") == false)
    }

    /// `decodeHTMLEntities` static helper should still decode named entities
    /// after the SwiftSoup-based reimplementation.
    @Test func decodeHTMLEntitiesStaticHelper() {
        let input = "Caf&eacute; &amp; cr&egrave;me &mdash; tr&egrave;s bon"
        let output = ArticleExtractor.decodeHTMLEntities(input)
        #expect(output.contains("Café"))
        #expect(output.contains("crème"))
        #expect(output.contains("très"))
        #expect(output.contains("&"))
        #expect(output.contains("\u{2014}"))
    }

    // MARK: - Hyphen-token regression tests (TechRadar/GIGA chrome leakage)

    @Test func hyphenatedShareClassIsRemoved() {
        let html = """
        <html><body>
        <article>
            <p>This is the actual article content with enough text to pass the extraction threshold for proper selection by the SwiftSoup pipeline used in tests.</p>
            <div class="social-share-list">
                <ul>
                    <li>Facebook</li>
                    <li>X</li>
                    <li>Pinterest</li>
                    <li>Flipboard</li>
                    <li>Threads</li>
                </ul>
            </div>
            <p>More body text after the share buttons that should still be present in the extracted output.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let (content, _) = extractor.extractContentWithFallback(from: html)

        #expect(content.contains("actual article content"))
        #expect(content.contains("More body text"))
        #expect(content.contains("Pinterest") == false)
        #expect(content.contains("Flipboard") == false)
        #expect(content.contains("Threads") == false)
    }

    @Test func hyphenatedNewsletterClassIsRemoved() {
        let html = """
        <html><body>
        <article>
            <p>First paragraph of the article body containing enough content to satisfy the minimum extraction threshold so this passes through Strategy 0.</p>
            <div class="newsletter-signup-form">
                <p>Sign up for breaking news, reviews, opinion, top tech deals, and more.</p>
                <p>You are now subscribed</p>
                <p>Your newsletter sign-up was successful</p>
            </div>
            <p>Second paragraph after the newsletter widget that should still appear in the extracted content.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let (content, _) = extractor.extractContentWithFallback(from: html)

        #expect(content.contains("First paragraph"))
        #expect(content.contains("Second paragraph"))
        #expect(content.contains("Sign up for breaking news") == false)
        #expect(content.contains("You are now subscribed") == false)
    }

    @Test func recommendedStoriesWidgetRemoved() {
        let html = """
        <html><body>
        <article>
            <p>The main article body text that contains enough content to pass the extraction minimum threshold without any issues whatsoever in the SwiftSoup pipeline.</p>
            <div class="recommended-stories-grid">
                <h3>You may also like</h3>
                <ul>
                    <li>Kanu di Manitu now streaming</li>
                    <li>Steam Deck review roundup</li>
                    <li>One Piece Netflix season 2</li>
                </ul>
            </div>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let (content, _) = extractor.extractContentWithFallback(from: html)

        #expect(content.contains("main article body text"))
        #expect(content.contains("Kanu di Manitu") == false)
        #expect(content.contains("One Piece Netflix") == false)
    }
}

// MARK: - ReadabilityExtractor Tests

@MainActor
struct ReadabilityExtractorTests {

    @Test func extractFromArticleTag() {
        let html = """
        <html><body>
        <nav><ul><li>Home</li><li>About</li></ul></nav>
        <article>
            <h1>Test Article Title</h1>
            <p>This is the main article content that should be extracted. It contains enough text to pass the minimum content threshold for extraction.</p>
            <p>Another paragraph with more substantial content to ensure we have enough text for the scoring algorithm.</p>
        </article>
        <footer>Copyright 2026</footer>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        #expect(result.textContent.isEmpty == false)
        #expect(result.textContent.contains("main article content"))
        #expect(result.textContent.contains("Home") == false)
        #expect(result.textContent.contains("Copyright") == false)
    }

    @Test func scoringPrefersArticleOverDiv() {
        let html = """
        <html><body>
        <div class="sidebar">
            <p>Sidebar content that should be scored lower than the main article because this is a sidebar element with navigation links.</p>
        </div>
        <article class="content">
            <p>Main article content that should be scored higher because it is in an article tag with content class. This paragraph contains enough text to pass the minimum threshold.</p>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        #expect(result.textContent.contains("Main article"))
        #expect(result.textContent.contains("Sidebar") == false)
    }

    @Test func removesNavigation() {
        let html = """
        <html><body>
        <nav>
            <ul>
                <li>Home</li>
                <li>Products</li>
                <li>Contact</li>
            </ul>
        </nav>
        <main>
            <p>This is the actual content of the page that we want to extract and display to the reader. It contains multiple sentences with enough length to pass the content threshold.</p>
        </main>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        #expect(result.textContent.contains("Products") == false)
        #expect(result.textContent.contains("actual content"))
    }

    @Test func extractsContentBlocks() {
        let html = """
        <html><body>
        <article>
            <h1>Article Title</h1>
            <p>First paragraph with enough content to be included.</p>
            <h2>Section Header</h2>
            <p>Second paragraph with enough content to be included.</p>
            <ul>
                <li>List item one</li>
                <li>List item two</li>
            </ul>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        #expect(result.contentBlocks.isEmpty == false)

        let blockTypes = result.contentBlocks.map { block -> String in
            switch block {
            case .heading: return "heading"
            case .paragraph: return "paragraph"
            case .bulletList: return "bulletList"
            default: return "other"
            }
        }

        #expect(blockTypes.contains("heading"))
        #expect(blockTypes.contains("paragraph"))
    }
}

// MARK: - ReadabilityExtractor Regression Tests

@MainActor
struct ReadabilityRegressionTests {

    @Test func textHasSpacesBetweenParagraphs() {
        let html = """
        <html><body>
        <article>
            <p>First paragraph with sufficient content for extraction.</p>
            <p>Second paragraph with sufficient content for extraction.</p>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        // Text must NOT concatenate across paragraph boundaries
        #expect(result.textContent.contains("extraction.Second") == false)
        #expect(result.textContent.contains("extraction."))
        #expect(result.textContent.contains("Second paragraph"))
    }

    @Test func textHasSpacesAfterInlineElements() {
        let html = """
        <html><body>
        <article>
            <p><span>Hello</span> <span>World</span> this is enough text to pass minimum content length for extraction purposes and ensure we get a valid candidate.</p>
            <p>Additional paragraph content to make the article long enough to be selected as the best content candidate by the scoring algorithm.</p>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        // Inline elements must not lose whitespace between them
        #expect(result.textContent.contains("HelloWorld") == false)
        #expect(result.textContent.contains("Hello World"))
    }

    @Test func nestedDivsPreserveContent() {
        let html = """
        <html><body>
        <article>
            <div class="content">
                <div class="inner">
                    <p>This deeply nested paragraph must not be lost during extraction and has enough content.</p>
                </div>
                <div class="another">
                    <p>Another nested paragraph that should also be preserved with sufficient content length.</p>
                </div>
            </div>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        #expect(result.textContent.contains("deeply nested paragraph"))
        #expect(result.textContent.contains("Another nested paragraph"))
    }

    @Test func articleContentHeaderNotRemoved() {
        // "article-content-header" should NOT be removed by the "header" negative pattern
        // because "article-content-header" is a single CSS class token, not the word "header"
        let html = """
        <html><body>
        <article>
            <div class="article-content-header">
                <p>This is the article header area with important introductory content that should be kept.</p>
            </div>
            <div class="article-body">
                <p>This is the main body content of the article with enough text to be meaningful.</p>
            </div>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        #expect(result.textContent.contains("introductory content"))
    }

    @Test func shortParagraphsNotDropped() {
        // Short paragraphs should still appear as ContentBlocks
        let html = """
        <html><body>
        <article>
            <p>Short intro.</p>
            <p>This is a longer paragraph with enough content to easily pass any minimum threshold for extraction.</p>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        // The short paragraph should be in content blocks
        let paragraphTexts = result.contentBlocks.compactMap { block -> String? in
            if case .paragraph(let text) = block {
                return String(text.characters)
            }
            return nil
        }

        #expect(paragraphTexts.contains(where: { $0.contains("Short intro") }))
    }

    @Test func hTMLEntitiesDecoded() {
        let html = """
        <html><body>
        <article>
            <p>Caf&eacute; au lait &amp; cr&egrave;me br&ucirc;l&eacute;e are delicious French treats that everyone should try at least once in their lifetime.</p>
            <p>These classic desserts and beverages have been enjoyed in France for centuries and remain popular worldwide today in many fine restaurants.</p>
        </article>
        </body></html>
        """

        let extractor = ReadabilityExtractor()
        let result = extractor.extract(from: html)

        #expect(result.textContent.contains("Café"))
        #expect(result.textContent.contains("&"))
        #expect(result.textContent.contains("crème"))
        #expect(result.textContent.contains("brûlée"))
        #expect(result.textContent.contains("&eacute;") == false)
    }
}
