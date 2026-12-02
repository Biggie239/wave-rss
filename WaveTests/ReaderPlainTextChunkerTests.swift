import Testing
import Foundation
@testable import Wave

struct ReaderPlainTextChunkerTests {

    @Test func shortTextStaysSingleChunk() {
        let text = String(repeating: "a", count: 100)
        let chunks = ReaderPlainTextChunker.chunks(from: text)
        #expect(chunks == [text])
        #expect(ReaderPlainTextChunker.shouldLazyRender(text) == false)
    }

    @Test func emptyReturnsEmpty() {
        #expect(ReaderPlainTextChunker.chunks(from: "") == [])
    }

    @Test func paragraphBreaksPreserveSeparatorsAndRejoin() {
        let paragraph = String(repeating: "word ", count: 50) // ~250 chars
        let text = Array(repeating: paragraph, count: 30).joined(separator: "\n\n")
        #expect(ReaderPlainTextChunker.shouldLazyRender(text))

        let chunks = ReaderPlainTextChunker.chunks(from: text)
        #expect(chunks.count == 30)
        #expect(chunks.first == paragraph + "\n\n")
        #expect(chunks.last == paragraph)
        #expect(chunks.joined() == text)
    }

    @Test func multipleBlankLinesPreserved() {
        // Stay above the lazy threshold so paragraph splitting runs.
        let block = String(repeating: "para ", count: 400)
        let text = block + "\n\n\n\n" + block + "\n\n" + block
        #expect(ReaderPlainTextChunker.shouldLazyRender(text))

        let paragraphChunks = ReaderPlainTextChunker.paragraphsPreservingSeparators(in: text)
        #expect(paragraphChunks.joined() == text)
        #expect(paragraphChunks.contains { $0 == "\n\n" })

        let chunks = ReaderPlainTextChunker.chunks(from: text)
        #expect(chunks.joined() == text)
    }

    @Test func unbrokenBlobIsSliced() {
        // Mirrors PerformanceSeeder: ~100 KB of "x" with no newlines.
        let text = String(repeating: "x", count: 100_000)
        #expect(ReaderPlainTextChunker.shouldLazyRender(text))

        let chunks = ReaderPlainTextChunker.chunks(from: text)
        #expect(chunks.count > 1)
        #expect(chunks.joined() == text)
        #expect(chunks.allSatisfy { $0.count <= ReaderPlainTextChunker.defaultMaxChunkCharacters })
    }

    @Test func whitespaceBreakPreferredInsideWindow() {
        // Need more than lazyThresholdCharacters (~4k) so slicing kicks in.
        let words = Array(repeating: "hello", count: 900).joined(separator: " ")
        #expect(ReaderPlainTextChunker.shouldLazyRender(words))
        #expect(words.count > ReaderPlainTextChunker.lazyThresholdCharacters)

        let chunks = ReaderPlainTextChunker.chunks(from: words, maxChunkCharacters: 2_000)
        #expect(chunks.count > 1)
        #expect(chunks.joined() == words)
        #expect(chunks.dropLast().allSatisfy { $0.count <= 2_000 })
        // Intermediate breaks should land on whitespace, not mid-"hello".
        for chunk in chunks.dropLast() {
            #expect(chunk.last?.isWhitespace == true)
        }
    }

    @Test func identifiedChunksUseStableStartOffsets() {
        let paragraph = String(repeating: "word ", count: 50)
        let text = Array(repeating: paragraph, count: 30).joined(separator: "\n\n")
        let identified = ReaderPlainTextChunker.identifiedChunks(from: text)
        #expect(identified.map(\.text).joined() == text)
        #expect(identified.map(\.id) == identified.map(\.startOffset))
        #expect(identified.first?.startOffset == 0)
        // Re-chunking the same text must produce identical identities.
        let again = ReaderPlainTextChunker.identifiedChunks(from: text)
        #expect(again.map(\.id) == identified.map(\.id))
        #expect(again.map(\.text) == identified.map(\.text))
    }
}
