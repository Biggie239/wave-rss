import Foundation
import SwiftData
import Testing
@testable import Wave

/// B-076: saves no longer fail silently.
@MainActor
struct SaveReportingTests {
    private struct SaveFailed: Error {}

    /// Holds the center's presentation pause until the test opens it, so
    /// no test depends on real time.
    private final class Gate: @unchecked Sendable {
        private let stream: AsyncStream<Void>
        private let continuation: AsyncStream<Void>.Continuation

        init() {
            (stream, continuation) = AsyncStream.makeStream()
        }

        func open() { continuation.yield() }

        func wait() async {
            var iterator = stream.makeAsyncIterator()
            _ = await iterator.next()
        }
    }

    private func makeCenter(_ gate: Gate) -> SaveFailureCenter {
        SaveFailureCenter(presentationDelay: .zero, sleep: { _ in await gate.wait() })
    }

    /// Lets the presentation task run; bounded by scheduler turns, not time.
    private func drain() async {
        for _ in 0..<200 { await Task.yield() }
    }

    @Test func successfulSaveReportsNothing() async {
        let gate = Gate()
        let center = makeCenter(gate)
        let saved = SaveReporting.perform(.userAction, "test", center: center) {}
        gate.open()
        await drain()
        #expect(saved)
        #expect(!center.isShowingFailure)
    }

    @Test func failedUserActionIsShownOnlyAfterThePause() async {
        let gate = Gate()
        let center = makeCenter(gate)
        let saved = SaveReporting.perform(.userAction, "test", center: center) { throw SaveFailed() }
        #expect(!saved)

        await drain()
        // Still paused: a closing confirmation dialog gets out of the way first.
        #expect(!center.isShowingFailure)

        gate.open()
        await drain()
        #expect(center.isShowingFailure)

        center.dismiss()
        #expect(!center.isShowingFailure)
    }

    /// Automatic work only logs: the next save retries, and a notice the
    /// person did not cause would be confusing.
    @Test func failedBackgroundSaveIsOnlyLogged() async {
        let gate = Gate()
        let center = makeCenter(gate)
        let saved = SaveReporting.perform(.background, "test", center: center) { throw SaveFailed() }
        gate.open()
        await drain()
        #expect(!saved)
        #expect(!center.isShowingFailure)
    }

    /// Review P2: each window has its own center; a failure in one window
    /// is not shown in another.
    @Test func failureIsShownOnlyInTheActingWindow() async {
        let gateA = Gate(), gateB = Gate()
        let windowA = makeCenter(gateA)
        let windowB = makeCenter(gateB)

        SaveReporting.perform(.userAction, "test", center: windowA) { throw SaveFailed() }
        gateA.open()
        gateB.open()
        await drain()

        #expect(windowA.isShowingFailure)
        #expect(!windowB.isShowingFailure)
    }

    @Test func dismissingDuringThePauseCancelsTheNotice() async {
        let gate = Gate()
        let center = makeCenter(gate)
        SaveReporting.perform(.userAction, "test", center: center) { throw SaveFailed() }
        await drain()

        center.dismiss()
        gate.open()
        await drain()

        #expect(!center.isShowingFailure)
    }

    @Test func deletingAFeedRemovesItsArticlesAndCounterOnly() throws {
        let container = try ModelContainerFactory.makeModelContainer(storeDirectory: TestStores.newDirectory())
        let context = container.mainContext
        let feed = RSSFeed(title: "Gone", url: URL(string: "https://example.org/feed")!)
        context.insert(feed)
        let other = UUID()
        for feedID in [feed.id, feed.id, other] {
            context.insert(Article(
                guid: UUID().uuidString,
                title: "A",
                publishedAt: Date(),
                url: URL(string: "https://example.org/\(UUID().uuidString)")!,
                feedID: feedID
            ))
        }
        FeedLocalUnread.set(2, for: feed.id, in: context)
        FeedLocalUnread.set(5, for: other, in: context)
        try context.save()
        let center = SaveFailureCenter(presentationDelay: .zero)

        let deleted = FeedDeletion.delete(feed, in: context, center: center)

        #expect(deleted)
        #expect(!center.isShowingFailure)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Article>()).map(\.feedID) == [other])
        let states = try context.fetch(FetchDescriptor<FeedLocalState>())
        #expect(states.map(\.feedID) == [other])
        #expect(FeedLocalUnread.count(for: other, in: context) == 5)
    }
}
