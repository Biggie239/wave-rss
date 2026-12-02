import Testing
import Foundation
@testable import Wave

struct ReaderFullContentPreparationTests {

    @Test func largeBodyWithoutStoredBlocksDefersStructuredParse() {
        let body = String(repeating: "x", count: 100_000)
        let strategy = ReaderFullContentPreparation.strategy(
            hasStoredBlocks: false,
            fullContent: body
        )
        #expect(strategy == .deferredStructuredParse)
    }

    @Test func smallBodyUsesSyncStructuredParse() {
        let strategy = ReaderFullContentPreparation.strategy(
            hasStoredBlocks: false,
            fullContent: "Short article body"
        )
        #expect(strategy == .syncStructuredParse)
    }

    @Test func storedBlocksWinEvenWhenBodyIsLarge() {
        let body = String(repeating: "x", count: 100_000)
        let strategy = ReaderFullContentPreparation.strategy(
            hasStoredBlocks: true,
            fullContent: body
        )
        #expect(strategy == .useStoredBlocks)
    }
}
