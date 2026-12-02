import Foundation

/// Render-time heuristic that decides whether a `.blockquote` block
/// should be styled as a pull-quote (large, centered, italic) or as a
/// standard inset blockquote.
///
/// Lives outside the View layer so the decision is unit-testable and
/// can be reused if pull-quote routing ever moves into the extractor.
/// Operates purely on the plain-text characters of the quote — no DOM
/// inspection, no schema change.
enum PullQuoteHeuristic {

    /// Quotes longer than this read as block-level citations / sidebar
    /// content, not as the magazine-style pull-quote treatment.
    static let maxCharCount = 200

    /// Quotes shorter than this are too sparse to anchor a centered
    /// magazine-style layout — they end up looking like orphaned text.
    static let minCharCount = 25

    /// True when the quote should be rendered as a pull-quote: a single,
    /// short line that lives well as centered, larger, italic emphasis.
    /// Multi-line quotes (dialogues, lists wrapped in `<blockquote>`)
    /// fall through to the regular blockquote branch.
    static func isPullQuote(_ plainText: String) -> Bool {
        let trimmed = plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minCharCount,
              trimmed.count <= maxCharCount else {
            return false
        }
        if trimmed.contains("\n") { return false }
        // Bullet/dialog markers tend to indicate structured quotes that
        // shouldn't get the centered treatment.
        if trimmed.contains("•") || trimmed.contains(" — ") && trimmed.contains(":") {
            return false
        }
        return true
    }
}
