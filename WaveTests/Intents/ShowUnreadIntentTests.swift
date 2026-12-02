import Testing
import Foundation
import AppIntents
@testable import Wave

@Suite(.tags(.intents))
@MainActor
struct ShowUnreadIntentTests {


    // MARK: - Helpers

    private func makeStore(articleCount: Int, allRead: Bool = false) -> InMemoryArticleStore {
        let now = Date()
        let articles = (0..<articleCount).map { i in
            InMemoryArticleStore.SeededArticle(
                title: "Article \(i + 1)",
                publishedAt: now.addingTimeInterval(Double(-i) * 100),
                isRead: allRead
            )
        }
        return InMemoryArticleStore(articles: articles)
    }

    private func makeEntity(title: String) -> ArticleEntity {
        let snapshot = ArticleSnapshot(id: UUID(), title: title, feedName: "Feed", isRead: false, isReadLater: false)
        return ArticleEntity(snapshot)
    }

    // MARK: - Clamp: limit 0 → treated as 1

    @Test func clampZeroLimitToOne() async throws {
        let store = makeStore(articleCount: 3)

        let result = try await ShowUnreadIntent.unreadEntities(limit: 0, store: store)

        #expect(result.count == 1)
    }

    // MARK: - Clamp: negative limit → treated as 1

    @Test func clampNegativeLimitToOne() async throws {
        let store = makeStore(articleCount: 3)

        let result = try await ShowUnreadIntent.unreadEntities(limit: -99, store: store)

        #expect(result.count == 1)
    }

    // MARK: - Clamp: huge limit → capped at 50

    @Test func clampHugeLimitToFifty() async throws {
        // Seed 60 articles so the store has more than 50.
        let store = makeStore(articleCount: 60)

        let result = try await ShowUnreadIntent.unreadEntities(limit: 99, store: store)

        #expect(result.count == 50)
    }

    // MARK: - Respects limit within valid range

    @Test func respectsValidLimit() async throws {
        let store = makeStore(articleCount: 10)

        let result = try await ShowUnreadIntent.unreadEntities(limit: 3, store: store)

        #expect(result.count == 3)
    }

    // MARK: - Maps snapshots to ArticleEntity

    @Test func mapsSnapshotsToEntities() async throws {
        let seed = InMemoryArticleStore.SeededArticle(title: "My Article", feedName: "Tech Feed")
        let store = InMemoryArticleStore(articles: [seed])

        let result = try await ShowUnreadIntent.unreadEntities(limit: 5, store: store)

        #expect(result.count == 1)
        #expect(result[0].id == seed.id)
        #expect(result[0].title == "My Article")
        #expect(result[0].feedName == "Tech Feed")
    }

    // MARK: - Dialog: 0 articles

    // The dialog strings are localized (de/en/es/fr), so these tests assert
    // structure — count, title, distinct singular/plural wording — instead of
    // exact German literals, which would only hold when the test host happens
    // to resolve the German localization.

    @Test func dialogTextForZeroArticles() {
        let text = ShowUnreadIntent.dialogText(for: [])

        #expect(text.isEmpty == false)
        #expect(text.contains("%") == false)
    }

    // MARK: - Dialog: 1 article

    @Test func dialogTextForOneArticle() {
        let entity = makeEntity(title: "Swift Concurrency")

        let text = ShowUnreadIntent.dialogText(for: [entity])

        #expect(text.contains("Swift Concurrency"))
        #expect(text != ShowUnreadIntent.dialogText(for: []))
        #expect(text.contains("%") == false)
    }

    // MARK: - Dialog: multiple articles

    @Test func dialogTextForMultipleArticles() {
        let entities = [makeEntity(title: "Newest"), makeEntity(title: "Older"), makeEntity(title: "Oldest")]

        let text = ShowUnreadIntent.dialogText(for: entities)

        #expect(text.contains("3"))
        #expect(text.contains("Newest"))
        #expect(text != ShowUnreadIntent.dialogText(for: [entities[0]]))
        #expect(text.contains("%") == false)
    }

    // MARK: - Dialog: titles are wrapped in locale-appropriate quotes

    @Test func dialogTextQuotesTitleWithBundleQuotationMarks() {
        let entity = makeEntity(title: "Swift Concurrency")

        let text = ShowUnreadIntent.dialogText(for: [entity])
        let locale = LocalizedQuotes.bundleLocale
        let expectedQuoted = "Swift Concurrency".localizedQuoted(locale: locale)

        #expect(text.contains(expectedQuoted))
    }

    // MARK: - Empty store returns empty array

    @Test func emptyStoreReturnsEmptyArray() async throws {
        let store = InMemoryArticleStore()  // no articles

        let result = try await ShowUnreadIntent.unreadEntities(limit: 5, store: store)

        #expect(result.isEmpty)
    }

    // MARK: - dialogText for 2 articles mentions count and newest title

    @Test func dialogTextForTwoArticlesMentionsCountAndNewestTitle() {
        let entities = [makeEntity(title: "Breaking News"), makeEntity(title: "Old Story")]

        let text = ShowUnreadIntent.dialogText(for: entities)

        #expect(text.contains("2"))
        #expect(text.contains("Breaking News"))
    }
}
