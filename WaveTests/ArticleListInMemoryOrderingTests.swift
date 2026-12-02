import Foundation
import SwiftData
import Testing
@testable import Wave

struct ArticleListInMemoryOrderingTests {
    @Test func newestKeepsInputOrder() {
        let articles = sampleArticles(titles: ["A", "B", "C"])
        let sorted = ArticleListInMemoryOrdering.sorted(articles, by: .newest)
        #expect(sorted.map(\.title) == ["A", "B", "C"])
    }

    @Test func oldestReversesNewestFirstInput() {
        let articles = sampleArticles(titles: ["A", "B", "C"])
        let sorted = ArticleListInMemoryOrdering.sorted(articles, by: .oldest)
        #expect(sorted.map(\.title) == ["C", "B", "A"])
    }

    @Test func titleSortsAscendingIgnoringCase() {
        let articles = sampleArticles(titles: ["zeta", "Alpha", "beta"])
        let sorted = ArticleListInMemoryOrdering.sorted(articles, by: .title)
        #expect(sorted.map(\.title) == ["Alpha", "beta", "zeta"])
    }

    @Test @MainActor func folderListDeliversOnlyTheFolderNewestFirstWithBodyOnDemand() throws {
        let configuration = ModelConfiguration(
            "Tests-FolderList-\(UUID().uuidString)",
            schema: Schema([Article.self]),
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: Article.self, configurations: configuration)
        let context = ModelContext(container)

        let folderFeed = UUID()
        let otherFolderFeed = UUID()
        let now = Date()
        let insert = { (title: String, feedID: UUID?, age: TimeInterval) in
            let article = Article(
                guid: title,
                title: title,
                publishedAt: now.addingTimeInterval(-age),
                url: URL(string: "https://example.com/\(title)")!,
                feedID: feedID
            )
            article.fullContent = "body of \(title)"
            context.insert(article)
        }
        insert("older", folderFeed, 100)
        insert("newer", folderFeed, 10)
        insert("other folder", otherFolderFeed, 1)
        insert("no feed", nil, 2)
        try context.save()

        let reader = ModelContext(container)
        let articles = try reader.fetch(.folderList(feedIDs: [folderFeed]))

        #expect(articles.map(\.title) == ["newer", "older"])
        #expect(articles.first?.fullContent == "body of newer")
        #expect(try reader.fetch(.folderList(feedIDs: [])).isEmpty)
    }

    private func sampleArticles(titles: [String]) -> [Article] {
        titles.map { title in
            Article(
                guid: "guid-\(title)",
                title: title,
                publishedAt: Date(),
                url: URL(string: "https://example.com/\(title)")!
            )
        }
    }
}
