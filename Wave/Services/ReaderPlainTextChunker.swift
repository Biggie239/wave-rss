import Foundation

/// One lazily rendered plain-text slice with a stable identity for `ForEach`.
struct ReaderPlainTextChunk: Identifiable, Equatable, Sendable {
    /// Source `Character` offset range start — stable for a given string
    /// and chunking policy (not the array index). Advanced via `String.count`.
    let startOffset: Int
    let text: String

    var id: Int { startOffset }
}

/// Splits a large plain-text reader body into lazily renderable chunks.
///
/// A single SwiftUI `Text` over ~100 KB (perf-seed fullContent) forces
/// full layout measurement and causes severe scroll hangs on fling.
/// Chunking keeps each view small so `LazyVStack` can defer off-screen work.
nonisolated enum ReaderPlainTextChunker {

    /// Soft target for a single chunk when the source has no paragraph breaks.
    static let defaultMaxChunkCharacters = 2_000

    /// Below this size, keep a single chunk — chunking overhead isn't worth it.
    static let lazyThresholdCharacters = 4_000

    /// Splits `text` into display chunks with stable start offsets.
    static func identifiedChunks(
        from text: String,
        maxChunkCharacters: Int = ReaderPlainTextChunker.defaultMaxChunkCharacters
    ) -> [ReaderPlainTextChunk] {
        let strings = chunks(from: text, maxChunkCharacters: maxChunkCharacters)
        var offset = 0
        var result: [ReaderPlainTextChunk] = []
        result.reserveCapacity(strings.count)
        for piece in strings {
            result.append(ReaderPlainTextChunk(startOffset: offset, text: piece))
            offset += piece.count
        }
        return result
    }

    /// Splits `text` into display chunks.
    ///
    /// 1. Prefer blank-line paragraphs (`\n\n`), **keeping the separators**
    ///    on the preceding chunk so LazyVStack spacing of 0 still matches
    ///    the prior single-`Text` paragraph gaps (including multiple blanks).
    /// 2. Oversized paragraphs (or a single unbroken blob) are sliced at
    ///    `maxChunkCharacters`, preferring breaks on whitespace.
    static func chunks(
        from text: String,
        maxChunkCharacters: Int = ReaderPlainTextChunker.defaultMaxChunkCharacters
    ) -> [String] {
        guard !text.isEmpty else { return [] }
        guard maxChunkCharacters > 0 else { return [text] }

        if text.count <= lazyThresholdCharacters {
            return [text]
        }

        let paragraphChunks = paragraphsPreservingSeparators(in: text)
        var result: [String] = []
        result.reserveCapacity(max(paragraphChunks.count, text.count / maxChunkCharacters + 1))

        for chunk in paragraphChunks {
            if chunk.count <= maxChunkCharacters {
                result.append(chunk)
            } else {
                result.append(contentsOf: slice(chunk, maxChunkCharacters: maxChunkCharacters))
            }
        }

        return result.isEmpty ? [text] : result
    }

    /// Whether the body is large enough that lazy chunk rendering is warranted.
    static func shouldLazyRender(_ text: String) -> Bool {
        text.count > lazyThresholdCharacters
    }

    /// Joining all chunks must reconstruct `text` byte-for-byte when only
    /// paragraph splitting occurred (hard slices may still split mid-run).
    static func paragraphsPreservingSeparators(in text: String) -> [String] {
        let parts = text.components(separatedBy: "\n\n")
        guard parts.count > 1 else { return [text] }

        var chunks: [String] = []
        chunks.reserveCapacity(parts.count)
        for index in parts.indices {
            if index < parts.count - 1 {
                chunks.append(parts[index] + "\n\n")
            } else if !parts[index].isEmpty || chunks.isEmpty {
                chunks.append(parts[index])
            }
        }
        return chunks
    }

    // MARK: - Private

    private static func slice(_ text: String, maxChunkCharacters: Int) -> [String] {
        var slices: [String] = []
        var start = text.startIndex

        while start < text.endIndex {
            let remaining = text[start...]
            if remaining.count <= maxChunkCharacters {
                let piece = String(remaining)
                if !piece.isEmpty { slices.append(piece) }
                break
            }

            let endLimit = text.index(start, offsetBy: maxChunkCharacters, limitedBy: text.endIndex)
                ?? text.endIndex
            let window = text[start..<endLimit]

            // Prefer breaking on the last whitespace in the window so we
            // don't split mid-word when the source actually has words.
            let breakIndex: String.Index
            if let whitespace = window.lastIndex(where: { $0.isWhitespace }) {
                breakIndex = text.index(after: whitespace)
            } else {
                breakIndex = endLimit
            }

            let piece = String(text[start..<breakIndex])
            if !piece.isEmpty {
                slices.append(piece)
            }
            start = breakIndex
        }

        return slices
    }
}
