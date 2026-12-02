import Testing
import Foundation
@testable import Wave

struct ContentQualityValidatorTests {

    @Test func confidenceReportMarksShareHeavyBlocksAsLowConfidence() {
        let blocks: [ContentBlock] = [
            .bulletList([
                AttributedString("X.com"),
                AttributedString("Facebook"),
                AttributedString("WhatsApp"),
                AttributedString("Link kopieren")
            ])
        ]

        let validator = ContentQualityValidator()
        let report = validator.evaluateStructuredContent(blocks: blocks, fullText: "Short body")

        #expect(report.tier == .low)
        #expect(report.reasons.contains(.suspiciousPhrases))
    }

    @Test func confidenceReportStaysHighForParagraphLedArticle() {
        let blocks: [ContentBlock] = [
            .heading(level: 2, text: AttributedString("Headline")),
            .paragraph(AttributedString("Long article paragraph with meaningful body text and no social chrome.")),
            .paragraph(AttributedString("Second paragraph with enough substance to look like real content."))
        ]

        let validator = ContentQualityValidator()
        let report = validator.evaluateStructuredContent(
            blocks: blocks,
            fullText: "Long article paragraph with meaningful body text and no social chrome. Second paragraph with enough substance to look like real content."
        )

        #expect(report.tier == .high)
    }

    @Test func rejectsShareHeavyStructuredContent() {
        let validator = ContentQualityValidator()
        let blocks: [ContentBlock] = [
            .bulletList([
                AttributedString("X.com"),
                AttributedString("Facebook"),
                AttributedString("WhatsApp"),
                AttributedString("Link kopieren"),
                AttributedString("Weitere Optionen zum Teilen")
            ]),
            .paragraph(AttributedString("Join the conversation and follow us for more updates."))
        ]

        #expect(validator.shouldPreferStructuredContent(
                blocks: blocks,
                fullText: "Short teaser paragraph for the actual article."
            ) == false)
    }

    @Test func acceptsArticleLikeStructuredContent() {
        let validator = ContentQualityValidator()
        let blocks: [ContentBlock] = [
            .heading(level: 2, text: AttributedString("Apple testet neue Glas Designs")),
            .paragraph(AttributedString("Apple is internally testing several glass inspired interface treatments for future releases according to people familiar with the prototypes.")),
            .bulletList([
                AttributedString("One prototype focuses on navigation chrome."),
                AttributedString("Another explores icon depth and reflections.")
            ]),
            .paragraph(AttributedString("The report also notes that none of the experiments are final product commitments and the concepts may change before release."))
        ]

        #expect(validator.shouldPreferStructuredContent(
                blocks: blocks,
                fullText: "Apple is internally testing several glass inspired interface treatments for future releases. The report also notes that none of the experiments are final product commitments."
            ))
    }

    @Test func confidenceReportDoesNotStayHighForCollapsedDigestChromeBlock() {
        let validator = ContentQualityValidator()
        let text = """
        New desktop assistants are testing whether readers want local tools to organize their daily clippings automatically. Posts from this author will be added to your daily email digest and your homepage feed. Posts from this topic will be added to your daily email digest and your homepage feed.
        """
        let blocks: [ContentBlock] = [
            .paragraph(AttributedString(text))
        ]

        let report = validator.evaluateStructuredContent(blocks: blocks, fullText: text)

        #expect(report.tier != .high)
        #expect(report.reasons.contains(.suspiciousPhrases) ||
            report.reasons.contains(.chromeLikeBlocks))
    }
}
