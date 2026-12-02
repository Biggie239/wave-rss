import Foundation

/// Pure helper that derives the plain-text source the Reader uses for
/// `.translationPresentation` and AI-summary input. Lives outside
/// `ReaderView` so the fallback chain (block → fullContent → summary
/// → title) is unit-testable without spinning a SwiftUI host.
///
/// Selection rule (first non-empty wins):
/// 1. `blocks` not empty → join `ContentBlockTTSWalker.utterances` with
///    blank lines. Mirrors the rendered article body.
/// 2. `fullContent` non-empty → decode HTML entities, strip tags,
///    collapse whitespace.
/// 3. `summary` non-empty.
/// 4. `title` (final fallback — never empty).
nonisolated enum ReaderTranslationTextSource {

    static func text(
        blocks: [ContentBlock],
        fullContent: String?,
        summary: String?,
        title: String
    ) -> String {
        if !blocks.isEmpty {
            let joined = ContentBlockTTSWalker.utterances(for: blocks)
                .joined(separator: "\n\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }

        if let fullContent, !fullContent.isEmpty {
            let stripped = stripHTML(fullContent)
            if !stripped.isEmpty { return stripped }
        }

        if let summary {
            let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return summary }
        }

        return title
    }

    /// Decode HTML entities, strip tags, collapse whitespace. Intended
    /// for translation input — losing inline structure is fine.
    static func stripHTML(_ html: String) -> String {
        let decoded = ArticleExtractor.decodeHTMLEntities(html)
        return decoded
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
