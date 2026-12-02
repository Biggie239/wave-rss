import Testing
import Foundation
@testable import Wave

/// Unit tests for `ArticleTextNormalizer` — Phase 1 of the audit's
/// recommended ArticleExtractor split. Locks the contract of the
/// pure post-extraction text helpers (entity decoding, whitespace
/// normalisation, navigation-bullet filtering, reading-time math)
/// so future extraction-pipeline changes can't silently regress
/// these.
struct ArticleTextNormalizerTests {

    // MARK: - decodeHTMLEntities

    @Test func decodesNamedEntities() {
        #expect(ArticleTextNormalizer.decodeHTMLEntities("Tom &amp; Jerry") == "Tom & Jerry")
        #expect(ArticleTextNormalizer.decodeHTMLEntities("&lt;hello&gt;") == "<hello>")
        #expect(ArticleTextNormalizer.decodeHTMLEntities("&quot;quoted&quot;") == "\"quoted\"")
    }

    @Test func decodesNumericReferences() {
        // &#8217; → ' (right single quotation mark, U+2019)
        #expect(ArticleTextNormalizer.decodeHTMLEntities("Apple&#8217;s revenue") == "Apple\u{2019}s revenue")
    }

    @Test func plainTextSurvivesUnchanged() {
        #expect(ArticleTextNormalizer.decodeHTMLEntities("No entities here.") == "No entities here.")
    }

    // MARK: - calculateReadingTime

    @Test func readingTimeFloorsAtOne() {
        #expect(ArticleTextNormalizer.calculateReadingTime("") == 1)
        #expect(ArticleTextNormalizer.calculateReadingTime("Just a few words.") == 1)
    }

    @Test func readingTimeSingleWordIsOne() {
        #expect(ArticleTextNormalizer.calculateReadingTime("hello") == 1)
    }

    @Test func readingTime200WordsIsOneMinute() {
        let words = Array(repeating: "word", count: 200).joined(separator: " ")
        #expect(ArticleTextNormalizer.calculateReadingTime(words) == 1)
    }

    @Test func readingTime400WordsIsTwoMinutes() {
        let words = Array(repeating: "word", count: 400).joined(separator: " ")
        #expect(ArticleTextNormalizer.calculateReadingTime(words) == 2)
    }

    @Test func readingTime1000WordsIsFiveMinutes() {
        let words = Array(repeating: "word", count: 1000).joined(separator: " ")
        #expect(ArticleTextNormalizer.calculateReadingTime(words) == 5)
    }

    @Test func readingTimeIgnoresEmptyTokens() {
        // Multiple consecutive spaces should not inflate the count.
        let text = "one    two\n\n\nthree"
        #expect(ArticleTextNormalizer.calculateReadingTime(text) == 1)
    }

    // MARK: - normalizeWhitespace

    @Test func normalizesCRLFToLF() {
        #expect(ArticleTextNormalizer.normalizeWhitespace("line1\r\nline2") == "line1\nline2")
        #expect(ArticleTextNormalizer.normalizeWhitespace("oldmac\rlinebreaks") == "oldmac\nlinebreaks")
    }

    @Test func collapsesMultipleSpacesAndTabs() {
        #expect(ArticleTextNormalizer.normalizeWhitespace("hello    world\t\there") == "hello world here")
    }

    @Test func capsConsecutiveBlankLinesAtTwo() {
        let input = "para1\n\n\n\n\npara2"
        #expect(ArticleTextNormalizer.normalizeWhitespace(input) == "para1\n\npara2")
    }

    @Test func stripsLeadingTrailingWhitespacePerLine() {
        #expect(ArticleTextNormalizer.normalizeWhitespace("   indented   \n   also   ") == "indented\nalso")
    }

    @Test func fixesSpacedPunctuation() {
        // Space before punctuation removed; space added after when
        // a letter follows.
        #expect(ArticleTextNormalizer.normalizeWhitespace("Hello ,world.How are you?") == "Hello, world. How are you?")
    }

    /// B-050: the old rule spaced out every period followed by a letter and
    /// broke abbreviations, domains and mail addresses in the stored full text.
    @Test(arguments: [
        "The launch lifted off at 6:33 a.m. EDT on Tuesday.",
        "Docking is planned for 11 p.m. local time.",
        "Contact the newsroom at press@example.org for details.",
        "Read more on example.com today.",
        "Some tools, e.g. Node.js, ship weekly.",
        "Das gilt z.B. in den U.S.A. und in Europa.",
        "Read Example.Com or contact press@example.Org for details.",
        "Built with Node.Js and served from www.wave.Example today.",
        "See https://news.example.org/story.Html for more.",
    ])
    func keepsPeriodsInsideAbbreviationsAndDomains(_ input: String) {
        #expect(ArticleTextNormalizer.normalizeWhitespace(input) == input)
    }

    @Test func stillSeparatesGluedSentences() {
        #expect(ArticleTextNormalizer.normalizeWhitespace("Der Fluss ist frei.Über ihn wacht ein Park.") == "Der Fluss ist frei. Über ihn wacht ein Park.")
        #expect(ArticleTextNormalizer.normalizeWhitespace("It works!Really?Yes") == "It works! Really? Yes")
    }

    @Test func emptyInputReturnsEmpty() {
        #expect(ArticleTextNormalizer.normalizeWhitespace("") == "")
    }

    // MARK: - filterNavigationBullets

    @Test func keepsNonBulletText() {
        let input = "This is a real article paragraph with content."
        #expect(ArticleTextNormalizer.filterNavigationBullets(input) == input)
    }

    @Test func filtersNavBulletKeyword() {
        let input = "\u{2022} Home\nReal article content here.\n\u{2022} Subscribe"
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result.contains("Home") == false)
        #expect(result.contains("Subscribe") == false)
        #expect(result.contains("Real article content here"))
    }

    @Test func filtersGermanNavBullets() {
        // Mixed-locale bullets — both English and German nav lists
        // are checked.
        let input = "\u{2022} Link kopieren\n\u{2022} Zur Merkliste hinzufügen\nReal content."
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result.contains("Link kopieren") == false)
        #expect(result.contains("Merkliste") == false)
        #expect(result.contains("Real content"))
    }

    @Test func filtersByMetadataPattern() {
        // "Image: The Verge" matches `^image:\s*` → drop.
        // "2 hours ago" matches the trailing-time pattern → drop.
        // The regular paragraph survives.
        let input = "Image: The Verge\n2 hours ago\nThe actual article body talks about iPhones and explains the new feature in detail."
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result.contains("Image: The Verge") == false)
        #expect(result.contains("2 hours ago") == false)
        #expect(result.contains("iPhones"))
    }

    @Test func filtersAuthorByteWithDate() {
        // "Emma RothJan 26" — common Verge byline-without-space
        // pattern.
        let input = "Emma RothJan 26\nThis is the article body that runs much longer."
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result.contains("Emma RothJan") == false)
        #expect(result.contains("article body"))
    }

    @Test func filtersVeryShortBullets() {
        // Bullets under 5 chars are almost always nav.
        let input = "\u{2022} TV\n\u{2022} AI\n\u{2022} This is a real bullet item with substantive content."
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result.contains("\u{2022} TV") == false)
        #expect(result.contains("\u{2022} AI") == false)
        #expect(result.contains("substantive content"))
    }

    @Test func keepsLongRealBullet() {
        // A long bullet with article-like content should survive.
        let input = "\u{2022} Apple announced new iPhones at their fall event with several feature upgrades."
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result.contains("Apple announced"))
    }

    @Test func filtersFormChrome() {
        let input = "Email (required)\nSign up\nThe rest of the article."
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result.contains("Email (required)") == false)
        #expect(result.contains("Sign up") == false)
        #expect(result.contains("rest of the article"))
    }

    @Test func preservesEmptyLines() {
        let input = "line1\n\nline2"
        let result = ArticleTextNormalizer.filterNavigationBullets(input)
        #expect(result == "line1\n\nline2")
    }
}
