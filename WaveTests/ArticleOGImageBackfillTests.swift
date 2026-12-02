import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct ArticleOGImageBackfillTests {

    init() {
        ArticleOGImageResolver.shared.resetForTesting()
    }

    private func candidate(_ n: Int) -> ArticleOGImageBackfill.Candidate {
        ArticleOGImageBackfill.Candidate(
            id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!,
            articleURL: URL(string: "https://example.com/\(n)")!
        )
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema([Article.self, RSSFeed.self, FeedLocalState.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @Test func selectRespectsLimitAndOrder() {
        let input = (1...5).map(candidate)
        let selected = ArticleOGImageBackfill.select(
            from: input,
            excluding: [],
            limit: 3
        )
        #expect(selected.map(\.articleURL.lastPathComponent) == ["1", "2", "3"])
    }

    @Test func selectSkipsAttemptedIDs() {
        let input = (1...4).map(candidate)
        let skipped = Set([input[0].id, input[2].id])
        let selected = ArticleOGImageBackfill.select(
            from: input,
            excluding: skipped,
            limit: 10
        )
        #expect(selected.map(\.articleURL.lastPathComponent) == ["2", "4"])
    }

    @Test func selectZeroLimitReturnsEmpty() {
        let selected = ArticleOGImageBackfill.select(
            from: [candidate(1)],
            excluding: [],
            limit: 0
        )
        #expect(selected.isEmpty)
    }

    @Test func oGImageFetcherExtractsOGImage() {
        let html = """
        <html><head>
        <meta property="og:image" content="https://a4.espncdn.com/combiner/i?img=%2Fphoto%2Fhero.jpg"/>
        </head></html>
        """
        let base = URL(string: "https://www.espn.com/story")!
        let url = OGImageFetcher.extractImageURL(from: html, baseURL: base)
        #expect(url?.absoluteString == "https://a4.espncdn.com/combiner/i?img=%2Fphoto%2Fhero.jpg")
    }

    @Test func oGImageFetcherFetchUsesInjectedSession() async {
        let articleURL = URL(string: "https://www.espn.com/story/1")!
        let ogURL = URL(string: "https://cdn.example.com/hero.jpg")!
        let html = Data(
            "<meta property=\"og:image\" content=\"\(ogURL.absoluteString)\"/>".utf8
        )

        let session = StubURLProtocol.makeSession { request in
            #expect(request.url == articleURL)
            let response = HTTPURLResponse(
                url: articleURL,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "text/html"]
            )!
            return (response, html)
        }
        defer { session.invalidateAndCancel() }
        let result = await OGImageFetcher.fetchOGImage(from: articleURL, session: session)
        #expect(result == ogURL)
    }

    @Test func oGImageFetcherSkipsUnsafeArticleURLSchemes() async {
        let session = StubURLProtocol.makeSession { _ in
            Issue.record("OG fetch must not hit the network for javascript: URLs")
            let url = URL(string: "javascript:alert(1)")!
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data())
        }
        defer { session.invalidateAndCancel() }
        let result = await OGImageFetcher.fetchOGImage(
            from: URL(string: "javascript:alert(1)")!,
            session: session
        )
        #expect(result == nil)
    }

    @Test func resolverQueuesWhenConcurrencySaturated() throws {
        let resolver = ArticleOGImageResolver.shared
        resolver.maxConcurrent = 0
        let context = try makeContext()
        for n in 1...5 {
            let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!
            resolver.enqueue(
                articleID: id,
                pageURL: URL(string: "https://example.com/\(n)")!,
                modelContext: context
            )
        }
        let counts = resolver.debugCounts
        #expect(counts.attempted == 0) // claimed only when a job finishes
        #expect(counts.running == 0)
        #expect(counts.pending == 5)
    }

    @Test func resolverSkipsDuplicateEnqueue() throws {
        let resolver = ArticleOGImageResolver.shared
        resolver.maxConcurrent = 0
        let context = try makeContext()
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!
        let url = URL(string: "https://example.com/dup")!
        resolver.enqueue(articleID: id, pageURL: url, modelContext: context)
        resolver.enqueue(articleID: id, pageURL: url, modelContext: context)
        #expect(resolver.debugCounts.pending == 1)
    }

    @Test func resolverResetInvalidatesPendingAndBumpsGeneration() throws {
        let resolver = ArticleOGImageResolver.shared
        resolver.maxConcurrent = 0
        let context = try makeContext()
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000088")!
        let url = URL(string: "https://example.com/retry")!
        resolver.enqueue(articleID: id, pageURL: url, modelContext: context)
        #expect(resolver.debugCounts.pending == 1)
        #expect(resolver.debugCounts.generation == 0)

        resolver.resetAttempts()

        #expect(resolver.debugCounts.pending == 0)
        #expect(resolver.debugCounts.generation == 1)
        // Same ID can enqueue again after reset (re-arm for visible cards).
        resolver.enqueue(articleID: id, pageURL: url, modelContext: context)
        #expect(resolver.debugCounts.pending == 1)
        #expect(resolver.debugCounts.generation == 1)
    }

    @Test func resolverApplyWritesImageURLByArticleID() throws {
        let context = try makeContext()
        let article = Article(
            guid: "g1",
            title: "ESPN Story",
            publishedAt: Date(),
            url: URL(string: "https://www.espn.com/story/1")!,
            feedID: UUID()
        )
        #expect(article.imageURL == nil)
        context.insert(article)
        try context.save()

        let imageURL = URL(string: "https://cdn.example.com/hero.jpg")!
        ArticleOGImageResolver.apply(
            imageURL: imageURL,
            articleID: article.id,
            modelContext: context
        )

        #expect(article.imageURL == imageURL)
    }

    @Test func stillNeedsImageReflectsNilImageURL() throws {
        let context = try makeContext()
        let article = Article(
            guid: "g2",
            title: "Needs Image",
            publishedAt: Date(),
            url: URL(string: "https://www.espn.com/story/2")!,
            feedID: UUID()
        )
        context.insert(article)
        try context.save()

        #expect(ArticleOGImageResolver.stillNeedsImage(articleID: article.id, modelContext: context))
        article.imageURL = URL(string: "https://cdn.example.com/hero.jpg")!
        try context.save()
        #expect(!ArticleOGImageResolver.stillNeedsImage(articleID: article.id, modelContext: context))
    }
}
