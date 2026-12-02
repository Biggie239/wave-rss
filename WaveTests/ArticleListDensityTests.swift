import Testing
import Foundation
import SwiftUI
@testable import Wave

@MainActor
struct ArticleListDensityTests {

    @Test func resolvedFallsBackToComfortableForUnknownRawValue() {
        #expect(ArticleListDensity.resolved(from: nil) == .comfortable)
        #expect(ArticleListDensity.resolved(from: "") == .comfortable)
        #expect(ArticleListDensity.resolved(from: "dense") == .comfortable)
        #expect(ArticleListDensity.resolved(from: "comfortable") == .comfortable)
        #expect(ArticleListDensity.resolved(from: "compact") == .compact)
    }

    @Test func articleCardEqualityChangesWithDensity() {
        let article = Article(
            guid: UUID().uuidString,
            title: "Density equality",
            publishedAt: Date(timeIntervalSince1970: 1_700_000_000),
            url: URL(string: "https://example.com/article")!
        )

        let comfortable = ArticleCardView(article: article, density: .comfortable)
        let alsoComfortable = ArticleCardView(article: article, density: .comfortable)
        let compact = ArticleCardView(article: article, density: .compact)

        #expect(comfortable == alsoComfortable)
        #expect(comfortable != compact)
    }

    @Test func articleCardEqualityChangesWithDynamicTypeSize() {
        let article = Article(
            guid: UUID().uuidString,
            title: "Dynamic Type equality",
            publishedAt: Date(timeIntervalSince1970: 1_700_000_000),
            url: URL(string: "https://example.com/article")!
        )

        let large = ArticleCardView(
            article: article,
            density: .compact,
            dynamicTypeSize: .large
        )
        let accessibility = ArticleCardView(
            article: article,
            density: .compact,
            dynamicTypeSize: .accessibility1
        )

        #expect(large != accessibility)
    }
}
