import Testing
import Foundation
@testable import Wave

/// Regression tests for `HomePagination.collectVisible` — the
/// page-internal walker behind `HomeView.fetchArticles`. The original
/// loop incremented the raw cursor by the full chunk size on every
/// iteration, even when the inner walk stopped early after collecting
/// enough visible items, which dropped any visible items that lived
/// in the rest of the chunk on the next page load. These tests pin
/// down the "advance by actual rows consumed" contract.
struct HomePaginationTests {

    // MARK: - Fixture

    private struct Item: Equatable {
        let id: Int
        let visible: Bool
    }

    private func makeItems(count: Int, visiblePattern: (Int) -> Bool) -> [Item] {
        (0..<count).map { Item(id: $0, visible: visiblePattern($0)) }
    }

    /// Build a fetcher that simulates SwiftData chunked fetches.
    /// `chunkSize` is the maximum chunk the underlying store would
    /// return; the helper requests offsets relative to a starting
    /// `rawOffset`, so we serve `items[rawOffset+localOffset ..<
    /// rawOffset+localOffset+chunkSize]`.
    private func chunkedFetcher(
        items: [Item],
        chunkSize: Int,
        startOffset: Int = 0
    ) -> (Int) -> [Item] {
        { localOffset in
            let lower = startOffset + localOffset
            guard lower < items.count else { return [] }
            let upper = min(lower + chunkSize, items.count)
            return Array(items[lower..<upper])
        }
    }

    // MARK: - Happy paths

    @Test func collectsExactlyPageSizeWhenAllVisible() {
        let items = makeItems(count: 200) { _ in true }
        let result = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100),
            isVisible: { $0.visible }
        )
        #expect(result.articles.count == 50)
        #expect(result.articles.first?.id == 0)
        #expect(result.articles.last?.id == 49)
        #expect(result.rawConsumed == 50)
    }

    @Test func returnsFewerWhenSourceExhausts() {
        let items = makeItems(count: 30) { _ in true }
        let result = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100),
            isVisible: { $0.visible }
        )
        #expect(result.articles.count == 30)
        #expect(result.rawConsumed == 30)
    }

    @Test func emptySourceReturnsZero() {
        let result = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: { _ in [] },
            isVisible: { (_: Item) in true }
        )
        #expect(result.articles.isEmpty)
        #expect(result.rawConsumed == 0)
    }

    // MARK: - The audit's specific regression

    /// The bug: chunk contains 100 visible items, pageSize is 50.
    /// Pre-fix: the loop took 100 visible items, returned the first 50
    /// and advanced the cursor by 100 — losing items 51-100 on the next
    /// page. Post-fix: the cursor advances by exactly 50 raw rows, so
    /// the next page picks up at item 50.
    @Test func fullyVisibleChunkExceedingPageSizeAdvancesByPageSizeOnly() {
        let items = makeItems(count: 200) { _ in true }
        let result = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100),
            isVisible: { $0.visible }
        )
        #expect(result.articles.count == 50)
        #expect(result.rawConsumed == 50)
    }

    /// Multi-page walk: build a cursor that uses `rawConsumed` as the
    /// next call's `startOffset`, and prove every visible item is
    /// surfaced exactly once across pages.
    @Test func twoConsecutivePagesCoverAllVisibleItemsWithoutGaps() {
        let items = makeItems(count: 200) { _ in true }
        var cursor = 0

        let page1 = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100, startOffset: cursor),
            isVisible: { $0.visible }
        )
        cursor += page1.rawConsumed

        let page2 = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100, startOffset: cursor),
            isVisible: { $0.visible }
        )
        cursor += page2.rawConsumed

        let combined = page1.articles.map(\.id) + page2.articles.map(\.id)
        #expect(combined == Array(0..<100))
    }

    // MARK: - Mixed visibility (showInHome=false)

    @Test func skipsHiddenItemsWithinChunk() {
        // Even-indexed items hidden, odd visible → 100 raw to get 50 visible
        let items = makeItems(count: 200) { $0.isMultiple(of: 2) ? false : true }
        let result = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100),
            isVisible: { $0.visible }
        )
        #expect(result.articles.count == 50)
        #expect(result.rawConsumed == 100)
        #expect(result.articles.allSatisfy { $0.id.isMultiple(of: 2) == false })
    }

    @Test func walksMultipleChunksWhenMostlyHidden() {
        // Only every 10th visible → 500 raw to get 50 visible
        let items = makeItems(count: 1000) { $0.isMultiple(of: 10) }
        let result = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100),
            isVisible: { $0.visible }
        )
        #expect(result.articles.count == 50)
        #expect(result.rawConsumed == 491)
    }

    @Test func stopsCleanlyWhenNothingVisible() {
        let items = makeItems(count: 100) { _ in false }
        let result = HomePagination.collectVisible(
            pageSize: 50,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100),
            isVisible: { $0.visible }
        )
        #expect(result.articles.isEmpty)
        #expect(result.rawConsumed == 100)
    }

    // MARK: - Edge cases

    @Test func zeroPageSizeReturnsEmpty() {
        let items = makeItems(count: 100) { _ in true }
        let result = HomePagination.collectVisible(
            pageSize: 0,
            fetchChunk: chunkedFetcher(items: items, chunkSize: 100),
            isVisible: { $0.visible }
        )
        #expect(result.articles.isEmpty)
        #expect(result.rawConsumed == 0)
    }
}
