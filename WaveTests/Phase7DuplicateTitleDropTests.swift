import Testing
import Foundation
@testable import Wave

@MainActor
struct Phase7DuplicateTitleDropTests {

    private let extractor = ArticleExtractor()

    // MARK: - Beta-Round-2 #3 regression — Engadget PS5 article

    @Test func dropsLeadingHeadingThatExactlyMatchesArticleTitle() throws {
        let html = """
        <html><body><article>
        <h1>Modder releases loader to turn the PS5 into a Linux system</h1>
        <p>This is the actual article body. It explains the modder's
        approach in detail and walks through the security implications
        of running unsigned code on a sealed console.</p>
        <p>The body continues for several more paragraphs with original
        reporting and context — none of which should be dropped by the
        title-deduplication pass.</p>
        <p>Closing context with details on Sony's expected response and
        the homebrew community's history with the PlayStation 4.</p>
        </article></body></html>
        """
        let result = extractor.extractBestResult(
            from: html,
            articleTitle: "Modder releases loader to turn the PS5 into a Linux system"
        )
        let headings = result.contentBlocks.compactMap { block -> String? in
            if case .heading(_, let text) = block { return String(text.characters) }
            return nil
        }
        #expect(!headings.contains(where: { $0.contains("Modder releases loader") }))
    }

    @Test func dropsLeadingHeadingWhenTitleIsSubstring() throws {
        // Page H1 has trailing "— Engadget" suffix; should still match
        // the article title via substring.
        let html = """
        <html><body><article>
        <h1>Modder releases PS5 Linux loader — Engadget</h1>
        <p>Article body content with substantive analysis.</p>
        <p>More analysis.</p>
        <p>Closing notes.</p>
        </article></body></html>
        """
        let result = extractor.extractBestResult(
            from: html,
            articleTitle: "Modder releases PS5 Linux loader"
        )
        let headings = result.contentBlocks.compactMap { block -> String? in
            if case .heading(_, let text) = block { return String(text.characters) }
            return nil
        }
        #expect(headings.isEmpty || !headings.contains { $0.contains("Modder releases PS5") })
    }

    @Test func keepsHeadingThatDoesNotMatchTitle() throws {
        // Section heading that isn't the article title — must NOT be
        // dropped just because it happens to be the first heading in
        // the body.
        let html = """
        <html><body><article>
        <h2>Background</h2>
        <p>Body paragraph one with substantive content.</p>
        <p>Body paragraph two with more substantive content.</p>
        <p>Body paragraph three.</p>
        </article></body></html>
        """
        let result = extractor.extractBestResult(
            from: html,
            articleTitle: "Modder releases PS5 Linux loader"
        )
        let headings = result.contentBlocks.compactMap { block -> String? in
            if case .heading(_, let text) = block { return String(text.characters) }
            return nil
        }
        #expect(headings == ["Background"])
    }

    @Test func noOpWhenArticleTitleIsNil() throws {
        // Backward-compat path: callers that don't pass an articleTitle
        // (older test sites, MozillaReadabilityWaveCleanupBenchmarkExtractor)
        // get the original sanitized blocks unchanged.
        let html = """
        <html><body><article>
        <h1>Some heading</h1>
        <p>Substantive article body content with several paragraphs of
        analysis and reporting.</p>
        <p>More body content with original reporting and context.</p>
        <p>Closing notes with additional detail.</p>
        </article></body></html>
        """
        let result = extractor.extractBestResult(from: html)
        let headings = result.contentBlocks.compactMap { block -> String? in
            if case .heading(_, let text) = block { return String(text.characters) }
            return nil
        }
        #expect(headings == ["Some heading"])
    }

    @Test func noOpWhenArticleTitleIsEmpty() throws {
        let html = """
        <html><body><article>
        <h1>Some heading</h1>
        <p>Long body content paragraph one.</p>
        <p>Long body content paragraph two.</p>
        <p>Long body content paragraph three.</p>
        </article></body></html>
        """
        let result = extractor.extractBestResult(from: html, articleTitle: "")
        let headings = result.contentBlocks.compactMap { block -> String? in
            if case .heading(_, let text) = block { return String(text.characters) }
            return nil
        }
        #expect(headings == ["Some heading"])
    }
}
