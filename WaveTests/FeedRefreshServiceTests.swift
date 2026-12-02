import Testing
import Foundation
import SwiftData
@testable import Wave

/// Unit tests for `FeedRefreshService` — Phase 3 of FeedManager
/// modularisation. Focuses on the pure dedup helper that survives
/// outside the network path.
///
/// Networked surfaces (`refreshFeed`, `refreshAllFeedsWithResult`)
/// would each need a `URLProtocol`-mocked URLSession plus a stub
/// delegate to record the side-effect ordering — useful end-to-end
/// coverage but better landed alongside a shared mock-URLSession
/// helper that several services can reuse (deferred to a separate
/// PR per the FeedSubscriptionService note). Here we lock the
/// dedup-by-GUID contract that's the actual logic the service owns.
struct FeedRefreshServiceTests {

    // MARK: - Fixtures

    private let feedID = UUID()

    private func articleData(
        guid: String,
        title: String = "T",
        urlPath: String = "/article",
        imageURL: URL? = nil
    ) -> ArticleData {
        ArticleData(
            guid: guid,
            title: title,
            author: nil,
            publishedAt: Date(timeIntervalSince1970: 1_700_000_000),
            url: URL(string: "https://example.com\(urlPath)")!,
            summary: nil,
            contentEncoded: nil,
            imageURL: imageURL
        )
    }

    // MARK: - makeNewArticles dedup

    @MainActor
    @Test func returnsAllWhenStoreIsEmpty() {
        let parsed = [
            articleData(guid: "g1"),
            articleData(guid: "g2"),
            articleData(guid: "g3")
        ]
        let result = FeedRefreshService.makeNewArticles(
            from: parsed,
            existingGUIDs: [],
            feedID: feedID
        )
        #expect(result.count == 3)
        #expect(result.map(\.guid) == ["g1", "g2", "g3"])
    }

    @MainActor
    @Test func filtersOutGUIDsThatAlreadyExist() {
        let parsed = [
            articleData(guid: "g1"),
            articleData(guid: "g2"),
            articleData(guid: "g3"),
            articleData(guid: "g4")
        ]
        let result = FeedRefreshService.makeNewArticles(
            from: parsed,
            existingGUIDs: ["g1", "g3"],
            feedID: feedID
        )
        #expect(result.map(\.guid) == ["g2", "g4"])
    }

    @MainActor
    @Test func returnsEmptyWhenAllGUIDsExist() {
        let parsed = [
            articleData(guid: "g1"),
            articleData(guid: "g2")
        ]
        let result = FeedRefreshService.makeNewArticles(
            from: parsed,
            existingGUIDs: ["g1", "g2"],
            feedID: feedID
        )
        #expect(result.isEmpty)
    }

    @MainActor
    @Test func emptyParsedReturnsEmpty() {
        let result = FeedRefreshService.makeNewArticles(
            from: [],
            existingGUIDs: ["g1"],
            feedID: feedID
        )
        #expect(result.isEmpty)
    }

    @MainActor
    @Test func preservesArticleOrder() {
        // The dedup should preserve the parser's output order so the
        // newest-first sort the publisher returned isn't shuffled.
        let parsed = [
            articleData(guid: "newest", title: "Newest"),
            articleData(guid: "middle", title: "Middle"),
            articleData(guid: "oldest", title: "Oldest")
        ]
        let result = FeedRefreshService.makeNewArticles(
            from: parsed,
            existingGUIDs: [],
            feedID: feedID
        )
        #expect(result.map(\.title) == ["Newest", "Middle", "Oldest"])
    }

    @MainActor
    @Test func stampsFeedIDOnEveryNewArticle() {
        let parsed = [
            articleData(guid: "g1"),
            articleData(guid: "g2")
        ]
        let result = FeedRefreshService.makeNewArticles(
            from: parsed,
            existingGUIDs: [],
            feedID: feedID
        )
        #expect(result.allSatisfy { $0.feedID == feedID })
    }

    @MainActor
    @Test func carriesImageURLThrough() {
        let imageURL = URL(string: "https://cdn.example.com/hero.jpg")!
        let parsed = [
            articleData(guid: "g1", imageURL: imageURL)
        ]
        let result = FeedRefreshService.makeNewArticles(
            from: parsed,
            existingGUIDs: [],
            feedID: feedID
        )
        #expect(result.first?.imageURL == imageURL)
    }

    // MARK: - Batch result shape

    @MainActor
    @Test func batchResultStructIsEquatable() {
        // Sanity check that the result struct's Equatable conformance
        // (used by callers like the manual-sync banner state) hasn't
        // drifted as fields evolve.
        let a = FeedRefreshBatchResult(
            total: 5, attempted: 5, succeeded: 4, failed: 1,
            failedFeedTitles: ["A"]
        )
        let b = FeedRefreshBatchResult(
            total: 5, attempted: 5, succeeded: 4, failed: 1,
            failedFeedTitles: ["A"]
        )
        let c = FeedRefreshBatchResult(
            total: 5, attempted: 5, succeeded: 5, failed: 0,
            failedFeedTitles: []
        )
        #expect(a == b)
        #expect(a != c)
    }
}
