import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct ArticleSortOrderTests {

    private func makeArticle(title: String, publishedAt: Date) -> Article {
        Article(
            guid: UUID().uuidString,
            title: title,
            publishedAt: publishedAt,
            url: URL(string: "https://example.com")!
        )
    }

    private var fixtures: [Article] {
        [
            makeArticle(title: "Bravo", publishedAt: Date(timeIntervalSince1970: 2_000)),
            makeArticle(title: "Älteste", publishedAt: Date(timeIntervalSince1970: 1_000)),
            makeArticle(title: "Charlie", publishedAt: Date(timeIntervalSince1970: 3_000)),
            makeArticle(title: "Aaron", publishedAt: Date(timeIntervalSince1970: 4_000))
        ]
    }

    // MARK: - Sort behaviour (regression for Phase 10 "Älteste zuerst" fix)

    @Test func newestSortsByPublishedAtDescending() {
        let sorted = fixtures.sorted(using: ArticleSortOrder.newest.sortDescriptors)
        let timestamps = sorted.map(\.publishedAt.timeIntervalSince1970)
        #expect(timestamps == [4_000, 3_000, 2_000, 1_000])
    }

    @Test func oldestSortsByPublishedAtAscending() {
        let sorted = fixtures.sorted(using: ArticleSortOrder.oldest.sortDescriptors)
        let timestamps = sorted.map(\.publishedAt.timeIntervalSince1970)
        #expect(timestamps == [1_000, 2_000, 3_000, 4_000])
        #expect(sorted.first?.title == "Älteste")
    }

    @Test func titleUsesLocalizedStandardComparator() {
        let sorted = fixtures.sorted(using: ArticleSortOrder.title.sortDescriptors)
        let titles = sorted.map(\.title)
        #expect(titles == ["Aaron", "Älteste", "Bravo", "Charlie"])
    }

    // MARK: - Display metadata

    @Test func iconForEachOrder() {
        #expect(ArticleSortOrder.newest.icon == "arrow.down")
        #expect(ArticleSortOrder.oldest.icon == "arrow.up")
        #expect(ArticleSortOrder.title.icon == "textformat")
    }

    @Test func allOrdersHaveDisplayNames() {
        for order in ArticleSortOrder.allCases {
            #expect(order.displayName.isEmpty == false)
        }
    }
}
