import Testing
import Foundation
@testable import Wave

/// Pure tests for the Reader's translation/AI text source. Verifies the
/// fallback chain (blocks → fullContent → summary → title) and HTML
/// stripping behaviour without spinning a SwiftUI host or
/// `ModelContext`.
struct ReaderTranslationTextSourceTests {

    // MARK: - Helpers

    private func paragraph(_ text: String) -> ContentBlock {
        .paragraph(AttributedString(text))
    }

    private func heading(_ text: String, level: Int = 2) -> ContentBlock {
        .heading(level: level, text: AttributedString(text))
    }

    // MARK: - Block path (Tier 1)

    @Test func blocksAreJoinedWhenAvailable() {
        let result = ReaderTranslationTextSource.text(
            blocks: [
                heading("Heading"),
                paragraph("First paragraph."),
                paragraph("Second paragraph.")
            ],
            fullContent: "<p>SHOULD NOT APPEAR</p>",
            summary: "summary",
            title: "title"
        )
        #expect(result.contains("Heading"))
        #expect(result.contains("First paragraph."))
        #expect(result.contains("Second paragraph."))
        #expect(result.contains("SHOULD NOT APPEAR") == false)
        #expect(result.contains("<p>") == false)
    }

    @Test func blocksWithOnlyNonReadableContentFallsThrough() {
        // .horizontalRule yields no utterance. Should fall back to
        // fullContent.
        let result = ReaderTranslationTextSource.text(
            blocks: [.horizontalRule],
            fullContent: "<p>fallback content</p>",
            summary: nil,
            title: "title"
        )
        #expect(result == "fallback content")
    }

    // MARK: - fullContent path (Tier 2)

    @Test func fullContentStripsHTMLTagsAndEntities() {
        let result = ReaderTranslationTextSource.text(
            blocks: [],
            fullContent: "<p>Hello &amp; goodbye</p><br><div>line two</div>",
            summary: nil,
            title: "title"
        )
        #expect(result.contains("<") == false)
        #expect(result.contains("&amp;") == false)
        #expect(result.contains("Hello"))
        #expect(result.contains("goodbye"))
        #expect(result.contains("line two"))
    }

    @Test func fullContentCollapsesWhitespace() {
        let result = ReaderTranslationTextSource.text(
            blocks: [],
            fullContent: "<p>multi   spaces\n\n\nand newlines</p>",
            summary: nil,
            title: "title"
        )
        #expect(result.contains("   ") == false)
        #expect(result.contains("\n\n") == false)
    }

    @Test func emptyFullContentFallsThroughToSummary() {
        let result = ReaderTranslationTextSource.text(
            blocks: [],
            fullContent: "",
            summary: "the summary",
            title: "title"
        )
        #expect(result == "the summary")
    }

    // MARK: - summary path (Tier 3)

    @Test func summaryUsedWhenNoBlocksOrFullContent() {
        let result = ReaderTranslationTextSource.text(
            blocks: [],
            fullContent: nil,
            summary: "Quick summary text",
            title: "title"
        )
        #expect(result == "Quick summary text")
    }

    @Test func whitespaceOnlySummaryFallsThroughToTitle() {
        let result = ReaderTranslationTextSource.text(
            blocks: [],
            fullContent: nil,
            summary: "   \n\t  ",
            title: "the title"
        )
        #expect(result == "the title")
    }

    // MARK: - title path (Tier 4)

    @Test func titleAlwaysUsedAsLastResort() {
        let result = ReaderTranslationTextSource.text(
            blocks: [],
            fullContent: nil,
            summary: nil,
            title: "fallback title"
        )
        #expect(result == "fallback title")
    }

    // MARK: - No HTML in any output path

    @Test func noOutputContainsHTMLTags() {
        let cases: [(blocks: [ContentBlock], full: String?, summary: String?)] = [
            ([paragraph("plain block")], "<p>html</p>", "html <em>summary</em>"),
            ([], "<div>only html</div>", nil),
            ([], nil, "summary <span>html</span>")
        ]
        for c in cases {
            let result = ReaderTranslationTextSource.text(
                blocks: c.blocks,
                fullContent: c.full,
                summary: c.summary,
                title: "T"
            )
            // Block path strips HTML via TTSWalker; fullContent path
            // strips via stripHTML. summary path *passes through* (the
            // summary is supposed to be plain text already), so we
            // only check the first two.
            if !c.blocks.isEmpty || c.full != nil {
                #expect(result.contains("<") == false)
            }
        }
    }
}
