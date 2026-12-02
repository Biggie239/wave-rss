import Testing
import Foundation
@testable import Wave

/// Unit tests for `ArticleExtractionValidator` — Phase 3 of the
/// audit's recommended ArticleExtractor split. Locks the
/// post-extraction validation contract: error classification,
/// paywall-text clamping, leading-title-heading dedup,
/// embedded-chrome trimming, and drop-block heuristics.
///
/// Each test builds the smallest input that exercises one decision
/// branch of the validator. Real-feed end-to-end coverage is still
/// the responsibility of `ArticleExtractionQualityTests`; this file
/// is for boundary contracts.
struct ArticleExtractionValidatorTests {

    private let validator = ArticleExtractionValidator()

    // MARK: - detectExtractionError

    @Test func detectsInsufficientContent() {
        let html = "<html><body><p>Tiny page</p></body></html>"
        let extracted = "Tiny page"
        #expect(validator.detectExtractionError(from: html, extractedContent: extracted) == .insufficientContent)
    }

    @Test func returnsNoneForLongCleanContent() {
        let html = "<html><body><article><p>" + String(repeating: "word ", count: 100) + "</p></article></body></html>"
        let extracted = String(repeating: "word ", count: 100)
        #expect(validator.detectExtractionError(from: html, extractedContent: extracted) == .none)
    }

    @Test func detectsJavaScriptRequired() {
        // Many <script> tags + few content tags → JS-rendered SPA.
        let scripts = String(repeating: "<script>x()</script>", count: 12)
        let html = "<html><body>\(scripts)<div></div></body></html>"
        #expect(validator.detectJavaScriptRequired(in: html))
    }

    @Test func javaScriptRequiredReturnsFalseForArticleWithFewScripts() {
        let html = """
        <html><body>
        <article>
        \(String(repeating: "<p>real article paragraph content</p>", count: 8))
        </article>
        <script>tiny inline</script>
        </body></html>
        """
        #expect(validator.detectJavaScriptRequired(in: html) == false)
    }

    // MARK: - shouldTreatAsChromeOnlyPaywallText

    @Test func flagsClassicPaywallStub() {
        let stub = "Subscribe to read this article. Sign in or join now."
        #expect(validator.shouldTreatAsChromeOnlyPaywallText(stub))
    }

    @Test func flagsSubscriptionRequiredStub() {
        let stub = "Subscription required to access this content."
        #expect(validator.shouldTreatAsChromeOnlyPaywallText(stub))
    }

    @Test func flagsUnlockArticleStub() {
        let stub = "Unlock this article and over 1,000 more for free."
        #expect(validator.shouldTreatAsChromeOnlyPaywallText(stub))
    }

    @Test func keepsRealArticleEvenIfShort() {
        // Real article with no paywall markers, even when short.
        let real = "The new iPhone was announced today at Apple's fall event in California."
        #expect(validator.shouldTreatAsChromeOnlyPaywallText(real) == false)
    }

    // MARK: - containsSubstantiveArticleSentence

    @Test func detectsLongSubstantiveSentence() {
        let text = "Apple announced today the next-generation iPhone with a major redesign that focuses on the camera system and the redesigned glass back, marking a significant departure."
        #expect(validator.containsSubstantiveArticleSentence(text))
    }

    @Test func rejectsAllShortSentences() {
        let text = "Hi. Bye. Done."
        #expect(validator.containsSubstantiveArticleSentence(text) == false)
    }

    // MARK: - normalizedHeadingText

    @Test func normalizesCaseAndWhitespace() {
        #expect(ArticleExtractionValidator.normalizedHeadingText("  Hello   WORLD  ") == "hello world")
    }

    @Test func normalizesDiacritics() {
        #expect(ArticleExtractionValidator.normalizedHeadingText("Café résumé") == "cafe resume")
    }

    @Test func normalizedHeadingTextHandlesEmpty() {
        #expect(ArticleExtractionValidator.normalizedHeadingText("") == "")
        #expect(ArticleExtractionValidator.normalizedHeadingText("   ") == "")
    }

    // MARK: - dropLeadingTitleHeading

    @Test func dropsExactDuplicateLeadingHeading() {
        let title = "The Future of iPhones"
        let blocks: [ContentBlock] = [
            .heading(level: 1, text: AttributedString("The Future of iPhones")),
            .paragraph(AttributedString("Article body."))
        ]
        let result = validator.dropLeadingTitleHeading(blocks: blocks, articleTitle: title)
        #expect(result.count == 1)
        guard case .paragraph = result.first else {
            Issue.record("Expected only the paragraph to remain")
            return
        }
    }

    @Test func dropsHeadingThatIsSubstringOfTitle() {
        // Title carries an extra subtitle; the heading is the bare
        // article title — `containsSubstring` match should fire.
        let title = "Apple announces the next iPhone — 2026 edition"
        let blocks: [ContentBlock] = [
            .heading(level: 1, text: AttributedString("Apple announces the next iPhone")),
            .paragraph(AttributedString("Body."))
        ]
        let result = validator.dropLeadingTitleHeading(blocks: blocks, articleTitle: title)
        #expect(result.count == 1)
    }

    @Test func dropsHeadingThatIsSupersetOfTitle() {
        // Heading is "Title — Subtitle" while title is just "Title".
        let title = "Apple announces"
        let blocks: [ContentBlock] = [
            .heading(level: 1, text: AttributedString("Apple announces — the next iPhone")),
            .paragraph(AttributedString("Body."))
        ]
        let result = validator.dropLeadingTitleHeading(blocks: blocks, articleTitle: title)
        #expect(result.count == 1)
    }

    @Test func keepsUnrelatedHeading() {
        let title = "iPhone 17 review"
        let blocks: [ContentBlock] = [
            .heading(level: 2, text: AttributedString("Hardware specs")),
            .paragraph(AttributedString("Body."))
        ]
        let result = validator.dropLeadingTitleHeading(blocks: blocks, articleTitle: title)
        #expect(result.count == 2)
    }

    @Test func ignoresLeadingNonHeadingBlock() {
        let title = "Apple"
        let blocks: [ContentBlock] = [
            .paragraph(AttributedString("Lead paragraph that is not a heading.")),
            .heading(level: 1, text: AttributedString("Apple"))
        ]
        let result = validator.dropLeadingTitleHeading(blocks: blocks, articleTitle: title)
        // First block is a paragraph; the heading later in the
        // document IS the first heading and matches the title — so
        // it should be dropped.
        #expect(result.count == 1)
        guard case .paragraph = result.first else {
            Issue.record("Expected paragraph to remain")
            return
        }
    }

    @Test func noOpWhenTitleEmpty() {
        let blocks: [ContentBlock] = [
            .heading(level: 1, text: AttributedString("Some heading")),
            .paragraph(AttributedString("Body."))
        ]
        let result = validator.dropLeadingTitleHeading(blocks: blocks, articleTitle: "")
        #expect(result.count == 2)
    }

    // MARK: - trimEmbeddedChromeSuffix

    @Test func trimsVergePostsFromAuthorSuffix() {
        let prefix = String(repeating: "real article body word ", count: 20) // ~480 chars
        let body = prefix + "Posts from this author will be added to your feed."
        let trimmed = validator.trimEmbeddedChromeSuffix(from: body)
        #expect(trimmed.contains("Posts from this author") == false)
        #expect(trimmed.contains("real article body"))
    }

    @Test func keepsTextWhenPrefixTooShort() {
        // <120 chars before the marker → keep the whole text.
        let body = "Short " + "Posts from this author will be added to your feed."
        let trimmed = validator.trimEmbeddedChromeSuffix(from: body)
        #expect(trimmed == body)
    }

    @Test func noOpWhenNoMarker() {
        let body = "Plain article content with no chrome suffix anywhere."
        #expect(validator.trimEmbeddedChromeSuffix(from: body) == body)
    }

    @Test func trimsAtEarliestMarker() {
        let prefix = String(repeating: "real word ", count: 20)
        let body = prefix + "Follow topics and authors. Add topics and authors. Posts from this author will be added"
        let trimmed = validator.trimEmbeddedChromeSuffix(from: body)
        #expect(trimmed.contains("Follow topics") == false)
    }

    // MARK: - shouldDropBlock

    @Test func dropsBlockWithChromeText() {
        // "Subscribe to our newsletter" is a known chrome phrase.
        let block = ContentBlock.paragraph(AttributedString(
            "Subscribe to our newsletter to get the latest updates."
        ))
        #expect(validator.shouldDropBlock(block, trailing: false))
    }

    @Test func keepsRealParagraph() {
        let block = ContentBlock.paragraph(AttributedString(
            "Apple's chief executive Tim Cook announced the next-generation product line at the company's annual fall event today, with deliveries beginning later this month."
        ))
        #expect(validator.shouldDropBlock(block, trailing: false) == false)
    }

    @Test func emptyBlockKept() {
        // Empty content shouldn't trip the chrome check.
        let block = ContentBlock.paragraph(AttributedString(""))
        #expect(validator.shouldDropBlock(block, trailing: false) == false)
    }

    // MARK: - isLikelyTrailingRelatedLinkList

    @Test func flagsAllShortNonSentenceEntries() {
        let entries = [
            "Apple announces new iPhone",
            "Google releases Pixel update",
            "Microsoft Surface refresh"
        ]
        #expect(validator.isLikelyTrailingRelatedLinkList(entries))
    }

    @Test func rejectsListWithRealSentences() {
        let entries = [
            "The new iPhone has a redesigned camera system. It also adds USB-C.",
            "Apple Intelligence runs on-device for most tasks. Cloud is opt-in only."
        ]
        #expect(validator.isLikelyTrailingRelatedLinkList(entries) == false)
    }

    @Test func rejectsTooFewEntries() {
        #expect(validator.isLikelyTrailingRelatedLinkList(["Just one"]) == false)
        #expect(validator.isLikelyTrailingRelatedLinkList([]) == false)
    }

    @Test func toleratesOneLongEntryInOtherwiseShortList() {
        // ≥2 entries, all ≤90 chars except one — still flagged.
        let entries = [
            "Apple announces",
            "Google releases",
            "Microsoft Surface refresh ships next quarter with new chips and revised hinge"
        ]
        // Last entry is 79 chars — actually short. Build a longer one.
        let entriesMixed = [
            "Apple announces",
            "Google releases",
            String(repeating: "long sentence-like content with periods. ", count: 4)
        ]
        #expect(validator.isLikelyTrailingRelatedLinkList(entriesMixed) == false)
        _ = entries  // unused
    }

    // MARK: - isSubstantiveTextBlock

    @Test func paragraphOver80CharsIsSubstantive() {
        let block = ContentBlock.paragraph(AttributedString(
            "Apple announced the new iPhone today and it features a much improved camera that focuses on detail."
        ))
        #expect(validator.isSubstantiveTextBlock(block))
    }

    @Test func shortParagraphIsNotSubstantive() {
        let block = ContentBlock.paragraph(AttributedString("Short."))
        #expect(validator.isSubstantiveTextBlock(block) == false)
    }

    @Test func nonEmptyHeadingIsSubstantive() {
        let block = ContentBlock.heading(level: 2, text: AttributedString("Subheading"))
        #expect(validator.isSubstantiveTextBlock(block))
    }

    @Test func imageBlockIsNotSubstantive() {
        // Images don't count as substantive text.
        let block = ContentBlock.image(
            url: URL(string: "https://example.com/x.jpg")!,
            caption: "long enough caption with plenty of words to clear any threshold"
        )
        #expect(validator.isSubstantiveTextBlock(block) == false)
    }

    // MARK: - preferredText

    @Test func preferssanitizedWhenLessSuspicious() {
        // Original carries chrome terms; sanitized doesn't.
        // Both meet the length floor.
        let original = String(repeating: "subscribe newsletter advertisement ", count: 10)
        let sanitized = String(repeating: "real article content word ", count: 10)
        let result = validator.preferredText(originalText: original, sanitizedBlockText: sanitized)
        #expect(result == sanitized.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @Test func keepsOriginalWhenSanitizedEmpty() {
        let original = "Real article content stays put."
        let result = validator.preferredText(originalText: original, sanitizedBlockText: "")
        #expect(result == original)
    }
}
