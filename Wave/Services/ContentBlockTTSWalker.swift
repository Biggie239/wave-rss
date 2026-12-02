import Foundation

/// Walks an article's `ContentBlock` tree and emits an ordered list of
/// readable plain-text utterances suitable for `AVSpeechSynthesizer`.
/// One utterance per block so the player can highlight progress
/// block-by-block (Phase 4 hook for the Read-Aloud feature; the actual
/// AV plumbing ships later).
///
/// Pure function with no UIKit/AVFoundation dependency so the walker is
/// trivially unit-testable and reusable from the Watch / Mac targets if
/// they ever land. Explicitly `nonisolated` so the synchronous helpers
/// remain callable from any actor — the module's default-MainActor
/// isolation would otherwise force every static call onto the main
/// thread, which is wrong for a pure data-walker.
nonisolated enum ContentBlockTTSWalker {

    /// Emits one entry per readable block. Skips structural / non-textual
    /// blocks (`.image` without caption, `.horizontalRule`, `.embed`,
    /// `.video`) so the speech queue never goes silent on a chrome-only
    /// segment of the article.
    static func utterances(for blocks: [ContentBlock]) -> [String] {
        blocks.compactMap(utterance(for:))
    }

    /// Single-block helper — useful when the player wants to advance one
    /// block at a time and skip blocks that produce no speech.
    static func utterance(for block: ContentBlock) -> String? {
        switch block {
        case .paragraph(let text):
            return cleaned(String(text.characters))

        case .heading(_, let text):
            return cleaned(String(text.characters))

        case .blockquote(let text):
            return cleaned(String(text.characters))

        case .bulletList(let items), .numberedList(let items):
            // Join list items with sentence-final punctuation so the TTS
            // engine inserts the natural between-item pause instead of
            // running them together as one giant breath group.
            let parts = items
                .map { cleaned(String($0.characters)) }
                .compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ". ")

        case .table(let headers, let rows):
            // Tables read row-by-row, header-row first when present.
            // Falls back to the row text when no header — better than
            // skipping the data entirely.
            var lines: [String] = []
            if !headers.isEmpty {
                lines.append(headers.joined(separator: ", "))
            }
            for row in rows {
                let nonEmpty = row.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                guard !nonEmpty.isEmpty else { continue }
                lines.append(nonEmpty.joined(separator: ", "))
            }
            let text = lines.joined(separator: ". ")
            return text.isEmpty ? nil : text

        case .image(_, let caption):
            // Image blocks only contribute speech when they carry a caption;
            // a captionless image just gets skipped (the alt-text-as-prose
            // path runs through the caption when the extractor picks it up).
            return caption.flatMap(cleaned)

        case .codeBlock:
            // Code is awkward to listen to and rarely meaningful via TTS.
            // Emit a placeholder so the listener knows something was here
            // without dictating the source.
            return String(localized: "Codeblock")

        case .horizontalRule, .embed, .video:
            return nil
        }
    }

    /// Total spoken character count across all blocks. Useful for
    /// estimating the audiobook-style "5 min remaining" indicator without
    /// re-walking the tree on every scroll tick.
    static func totalCharacterCount(for blocks: [ContentBlock]) -> Int {
        utterances(for: blocks).reduce(0) { $0 + $1.count }
    }

    // MARK: - Helpers

    private static func cleaned(_ raw: String) -> String? {
        let normalized = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ") // non-breaking space
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }
}
