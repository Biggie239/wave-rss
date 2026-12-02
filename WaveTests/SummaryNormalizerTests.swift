import Testing
import Foundation
@testable import Wave

@MainActor
struct SummaryNormalizerTests {

    // MARK: - Nil / empty input

    @Test func returnsNilForNilInput() {
        #expect(SummaryNormalizer.normalize(nil) == nil)
    }

    @Test func returnsNilForEmptyString() {
        #expect(SummaryNormalizer.normalize("") == nil)
    }

    @Test func returnsNilForWhitespaceOnlyString() {
        #expect(SummaryNormalizer.normalize("   \n  \t  ") == nil)
    }

    @Test func returnsNilForVeryShortStub() {
        // "Read more →" alone collapses to empty after trailer-strip,
        // which is below the 40-char floor → return nil so the card
        // hides the summary row entirely.
        #expect(SummaryNormalizer.normalize("Read more →") == nil)
    }

    @Test func returnsNilForShortBlurbBelowFloor() {
        // 25 chars — would render as a half-line stub. Hide instead.
        #expect(SummaryNormalizer.normalize("A short Daring blurb only") == nil)
    }

    // MARK: - Whitespace normalization

    @Test func collapsesInternalWhitespaceAndNBSP() {
        let input = "First   sentence.\u{00A0}\u{00A0}Second sentence with extra   spaces inside."
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.contains("  ") == false)
        #expect(result!.contains("\u{00A0}") == false)
    }

    @Test func replacesNewlinesAndTabsWithSpaces() {
        let input = "Line one is sufficiently long to clear the floor.\nLine two also adds enough.\tDone."
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.contains("\n") == false)
        #expect(result!.contains("\t") == false)
    }

    // MARK: - Trailer stripping

    @Test func stripsWordPressAppearedFirstOnTrailer() {
        let input = "Apple announced Q2 results today, beating analyst expectations on iPhone revenue. The post Apple beats Q2 expectations appeared first on 9to5Mac."
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.contains("appeared first on") == false)
        #expect(result!.contains("9to5Mac") == false)
        #expect(result!.contains("Apple announced Q2 results"))
    }

    @Test func stripsContinueReadingTrailer() {
        let input = "The new Pixel ships with a refined camera tuning and a slightly larger battery. Continue reading the post"
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.lowercased().contains("continue reading") == false)
    }

    @Test func stripsReadMoreTrailerWithArrow() {
        let input = "Substantial article body content here that is definitely longer than the floor. Read more →"
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.contains("Read more") == false)
        #expect(result!.contains("→") == false)
    }

    @Test func stripsBracketedEllipsisTrailer() {
        let input = "Article preview that runs long enough to clear the minimum floor easily. […]"
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.contains("[…]") == false)
        #expect(result!.contains("[...") == false)
    }

    @Test func stripsGermanWeiterlesenTrailer() {
        let input = "Der Artikel beschreibt die neuesten Entwicklungen rund um das Apple-Quartalsergebnis. Weiterlesen"
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.lowercased().contains("weiterlesen") == false)
    }

    @Test func stripsChainedTrailers() {
        // Some feeds glue multiple trailers together. Two-pass strip
        // catches "Read more → The post X appeared first on Y."
        let input = "Engadget covers the latest AI partnership announcement in detail today. Read more → The post AI deal appeared first on Engadget."
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.contains("Read more") == false)
        #expect(result!.contains("appeared first on") == false)
    }

    // MARK: - Length cap

    @Test func truncatesAtSentenceBoundaryWhenWithinWindow() {
        // 320-char input with a sentence end at ~270 — should cut there.
        let input = String(repeating: "A. ", count: 80) + " Tail beyond cap."
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.count <= SummaryNormalizer.maxCharacters)
    }

    @Test func truncatesWithEllipsisWhenNoSentenceBoundaryNearby() {
        // 400 chars, no sentence terminators in the last 120 — should
        // cut at the last word boundary and append `…`.
        let input = String(repeating: "longwordrun ", count: 40)
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.count <= SummaryNormalizer.maxCharacters + 1)
        #expect(result!.hasSuffix("…"))
    }

    @Test func keepsShortInputUnchanged() {
        let input = "A perfectly reasonable preview that sits well below the cap and above the floor."
        let result = SummaryNormalizer.normalize(input)
        #expect(result == input)
    }

    // MARK: - Idempotence

    @Test func normalizeIsIdempotent() {
        let raw = "Some article preview text. The post Some article preview text appeared first on Wave."
        let once = SummaryNormalizer.normalize(raw)
        let twice = SummaryNormalizer.normalize(once)
        #expect(once == twice)
    }

    // MARK: - Real-world shapes

    @Test func handlesDaringFireballStyleShortBlurb() {
        // Daring Fireball ships a short link blurb. If it's below floor,
        // hide. Above floor, keep as-is.
        let short = "★ A short note."
        #expect(SummaryNormalizer.normalize(short) == nil)

        let above = "★ A note worth reading on Apple's Q2 numbers and what they imply."
        let result = SummaryNormalizer.normalize(above)
        #expect(result == above)
    }

    @Test func handlesEngadgetStyleParagraph() {
        let input = "Apple released its second-quarter earnings report on Thursday afternoon, posting record revenue from services and a stronger-than-expected iPhone segment despite ongoing supply concerns in the Greater China region. Analysts had projected slower iPhone growth heading into the quarter, but device upgrades from older models contributed meaningfully. The post Apple Q2 results appeared first on Engadget."
        let result = SummaryNormalizer.normalize(input)
        #expect(result != nil)
        #expect(result!.contains("appeared first on") == false)
        #expect(result!.count <= SummaryNormalizer.maxCharacters)
        #expect(result!.contains("Apple released its second-quarter"))
    }
}
