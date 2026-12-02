import Testing
import Foundation
@testable import Wave

@MainActor
struct InitialFeedSeedingTests {
    private func urls(_ count: Int) -> [URL] {
        (0..<count).compactMap { URL(string: "https://example.com/feed\($0).xml") }
    }

    @Test func runsSeveralFeedsAtOnceButNeverMoreThanTheLimit() async {
        let seeding = InitialFeedSeeding()
        var active = 0
        var peak = 0
        var added: Set<URL> = []

        seeding.begin()
        await seeding.run(urls: urls(12), maxConcurrent: 3) { url in
            active += 1
            peak = max(peak, active)
            try? await Task.sleep(for: .milliseconds(20))
            added.insert(url)
            active -= 1
        }

        #expect(peak == 3)
        #expect(added.count == 12)
    }

    @Test func seedingStaysActiveUntilTheLastFeedIsDone() async {
        let seeding = InitialFeedSeeding()
        var seenRunning: [Bool] = []

        seeding.begin()
        await seeding.run(urls: urls(4), maxConcurrent: 2) { _ in
            try? await Task.sleep(for: .milliseconds(5))
            seenRunning.append(seeding.isRunning)
        }

        #expect(seenRunning == [true, true, true, true])
        #expect(!seeding.isRunning)
    }

    @Test func emptySelectionEndsSeedingImmediately() async {
        let seeding = InitialFeedSeeding()
        seeding.begin()
        await seeding.run(urls: []) { _ in }
        #expect(!seeding.isRunning)
    }
}
