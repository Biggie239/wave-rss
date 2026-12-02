import Testing
import Foundation
@testable import Wave

@MainActor
struct ContentBlockTTSWalkerTests {

    @Test func emitsParagraphText() {
        let blocks: [ContentBlock] = [
            .paragraph(AttributedString("First paragraph."))
        ]
        #expect(ContentBlockTTSWalker.utterances(for: blocks) == ["First paragraph."])
    }

    @Test func emitsHeadingsBlockquotesAndBulletLists() {
        let blocks: [ContentBlock] = [
            .heading(level: 1, text: AttributedString("Title")),
            .paragraph(AttributedString("Body intro.")),
            .blockquote(AttributedString("A quoted line.")),
            .bulletList([
                AttributedString("First item"),
                AttributedString("Second item"),
                AttributedString("Third item")
            ])
        ]
        #expect(ContentBlockTTSWalker.utterances(for: blocks) == [
                "Title",
                "Body intro.",
                "A quoted line.",
                "First item. Second item. Third item"
            ])
    }

    @Test func skipsEmptyAndStructuralBlocks() {
        let blocks: [ContentBlock] = [
            .horizontalRule,
            .embed(html: "<iframe></iframe>", estimatedHeight: 200),
            .video(url: URL(string: "https://example.com/v")!, posterURL: nil),
            .image(url: URL(string: "https://example.com/img")!, caption: nil),
            .paragraph(AttributedString("Audible content."))
        ]
        #expect(ContentBlockTTSWalker.utterances(for: blocks) == ["Audible content."])
    }

    @Test func readsImageCaptionWhenPresent() {
        let blocks: [ContentBlock] = [
            .image(url: URL(string: "https://x.com/i")!, caption: "Apollo 11 lifts off")
        ]
        #expect(ContentBlockTTSWalker.utterances(for: blocks) == ["Apollo 11 lifts off"])
    }

    @Test func codeBlockEmitsLocalisedPlaceholder() {
        let blocks: [ContentBlock] = [
            .codeBlock("let x = 42")
        ]
        let result = ContentBlockTTSWalker.utterances(for: blocks)
        #expect(result.count == 1)
        // Doesn't dictate the source — emits the localised "Codeblock" label.
        #expect(result.first != "let x = 42")
    }

    @Test func tablesReadHeaderRowFirstThenDataRows() {
        let blocks: [ContentBlock] = [
            .table(
                headers: ["Year", "Score"],
                rows: [
                    ["2024", "44"],
                    ["2025", "48"]
                ]
            )
        ]
        #expect(ContentBlockTTSWalker.utterances(for: blocks) == ["Year, Score. 2024, 44. 2025, 48"])
    }

    @Test func normalisesNonBreakingSpacesAndNewlines() {
        let withWeirdWhitespace = AttributedString("Multi\u{00A0}word\nphrase  with\u{00A0}NBSPs.")
        let blocks: [ContentBlock] = [.paragraph(withWeirdWhitespace)]
        let result = ContentBlockTTSWalker.utterances(for: blocks).first
        #expect(result == "Multi word phrase with NBSPs.")
    }

    @Test func totalCharacterCountSumsUtterances() {
        let blocks: [ContentBlock] = [
            .paragraph(AttributedString("Hello.")),    // 6 chars
            .paragraph(AttributedString("World.")),    // 6 chars
            .horizontalRule
        ]
        #expect(ContentBlockTTSWalker.totalCharacterCount(for: blocks) == 12)
    }
}
