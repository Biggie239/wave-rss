import Testing
import Foundation
import SwiftData
@testable import Wave

struct ReviewPromptPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let calendar = Calendar(identifier: .gregorian)

    private func shouldRequest(
        articles: Int = 10,
        days: Int = 3,
        version: String = "2.2",
        history: ReviewPromptPolicy.History = .init()
    ) -> Bool {
        ReviewPromptPolicy.shouldRequest(
            articlesRead: articles,
            readingDays: days,
            currentVersion: version,
            history: history,
            now: now,
            calendar: calendar
        )
    }

    @Test func asksOnceThresholdsAreMet() {
        #expect(shouldRequest())
    }

    @Test func waitsForEnoughArticles() {
        #expect(!shouldRequest(articles: 9))
    }

    @Test func waitsForEnoughReadingDays() {
        #expect(!shouldRequest(articles: 40, days: 2))
    }

    @Test func asksAtMostOncePerVersion() {
        let history = ReviewPromptPolicy.History(
            lastPromptedVersion: "2.2",
            lastPromptDate: now.addingTimeInterval(-400 * 86_400)
        )
        #expect(!shouldRequest(history: history))
    }

    @Test func newVersionStillWaitsNinetyDays() {
        let recent = ReviewPromptPolicy.History(
            lastPromptedVersion: "2.1",
            lastPromptDate: calendar.date(byAdding: .day, value: -89, to: now)
        )
        #expect(!shouldRequest(history: recent))

        let old = ReviewPromptPolicy.History(
            lastPromptedVersion: "2.1",
            lastPromptDate: calendar.date(byAdding: .day, value: -90, to: now)
        )
        #expect(shouldRequest(history: old))
    }
}

@MainActor
struct ReviewPromptCoordinatorTests {
    private let container: ModelContainer
    private let defaults: UserDefaults
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: ReadingStats.self, configurations: config)
        let suite = "ReviewPromptCoordinatorTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    private func addDay(offset: Int, articles: Int) {
        let stats = ReadingStats(date: now.addingTimeInterval(Double(-offset) * 86_400))
        stats.articlesRead = articles
        container.mainContext.insert(stats)
    }

    private func claim(version: String = "2.2") -> Bool {
        ReviewPromptCoordinator.claimPromptIfEligible(
            modelContext: container.mainContext,
            store: ReviewPromptStore(defaults: defaults),
            currentVersion: version,
            now: now
        )
    }

    @Test func claimsOnceWhenHistoryIsLongEnoughThenRemembers() {
        addDay(offset: 0, articles: 4)
        addDay(offset: 1, articles: 3)
        addDay(offset: 2, articles: 3)

        #expect(claim())
        #expect(!claim())
        #expect(ReviewPromptStore(defaults: defaults).history.lastPromptedVersion == "2.2")
    }

    @Test func daysWithoutReadingDoNotCount() {
        addDay(offset: 0, articles: 8)
        addDay(offset: 1, articles: 2)
        addDay(offset: 2, articles: 0)

        #expect(!claim())
        #expect(ReviewPromptStore(defaults: defaults).history.lastPromptDate == nil)
    }
}

@MainActor
struct ReviewPromptTriggerTests {
    private func run(visible: Set<UUID>, eligible: Bool = true) async -> (claims: Int, requests: Int) {
        var claims = 0
        var requests = 0
        await ReviewPromptCoordinator.promptAfterReaderClosed(
            settleDelay: .zero,
            visibleArticleIDs: { visible },
            claim: { claims += 1; return eligible },
            request: { requests += 1 }
        )
        return (claims, requests)
    }

    @Test func asksOnceNoReaderIsOpen() async {
        let result = await run(visible: [])
        #expect(result.claims == 1)
        #expect(result.requests == 1)
    }

    @Test func staysQuietWhenAnotherArticleOpenedMeanwhile() async {
        let result = await run(visible: [UUID()])
        #expect(result.claims == 0)
        #expect(result.requests == 0)
    }

    @Test func staysQuietWhenPolicyDeclines() async {
        let result = await run(visible: [], eligible: false)
        #expect(result.claims == 1)
        #expect(result.requests == 0)
    }
}
