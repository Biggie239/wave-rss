import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct ArticleBatchSelectionTests {
    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let modelContainer = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(modelContainer)
    }

    private func makeArticle(in modelContext: ModelContext, id: UUID = UUID(), isRead: Bool = false) -> Article {
        let article = Article(
            guid: UUID().uuidString,
            title: "Test \(id.uuidString)",
            publishedAt: Date(),
            url: URL(string: "https://example.com/\(id.uuidString)")!,
            feedID: UUID()
        )
        article.id = id
        article.isRead = isRead
        modelContext.insert(article)
        return article
    }

    @Test func aboveExcludesCurrentAndReturnsUnreadOnly() throws {
        let modelContext = try makeModelContext()
        let first = makeArticle(in: modelContext, isRead: false)
        let second = makeArticle(in: modelContext, isRead: true)
        let current = makeArticle(in: modelContext, isRead: false)
        let fourth = makeArticle(in: modelContext, isRead: false)

        let result = unreadDirectionalTargets(
            in: [first, second, current, fourth],
            around: current.id,
            direction: .above
        )

        #expect(result.map(\.id) == [first.id])
    }

    @Test func belowExcludesCurrentAndReturnsUnreadOnly() throws {
        let modelContext = try makeModelContext()
        let first = makeArticle(in: modelContext, isRead: false)
        let current = makeArticle(in: modelContext, isRead: false)
        let third = makeArticle(in: modelContext, isRead: true)
        let fourth = makeArticle(in: modelContext, isRead: false)

        let result = unreadDirectionalTargets(
            in: [first, current, third, fourth],
            around: current.id,
            direction: .below
        )

        #expect(result.map(\.id) == [fourth.id])
    }

    @Test func missingCurrentIDReturnsEmpty() throws {
        let modelContext = try makeModelContext()
        let result = unreadDirectionalTargets(
            in: [makeArticle(in: modelContext), makeArticle(in: modelContext)],
            around: UUID(),
            direction: .above
        )

        #expect(result.isEmpty)
    }
}
