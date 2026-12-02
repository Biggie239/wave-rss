import Foundation

nonisolated struct RSSParser: Sendable {
    private let feedKitAdapter: FeedKitAdapter

    init(feedKitAdapter: FeedKitAdapter = FeedKitAdapter()) {
        self.feedKitAdapter = feedKitAdapter
    }

    /// Same as `parse(data:feedURL:)` but hops to the concurrent pool.
    /// `nonisolated` alone stays on the caller's actor under Swift 6.2
    /// (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`); refresh/subscribe
    /// must `await` this so XML/FeedKit work does not sit on Main.
    @concurrent
    func parseOffMain(data: Data, feedURL: URL) async throws -> RSSFeedData {
        try Task.checkCancellation()
        return try parse(data: data, feedURL: feedURL)
    }

    /// Parses feed data via the FeedKit-backed adapter.
    func parse(data: Data, feedURL: URL) throws -> RSSFeedData {
        try feedKitAdapter.parse(data: data, feedURL: feedURL)
    }
}

nonisolated struct RSSFeedData: Sendable {
    var title: String
    var description: String?
    var siteURL: URL?
    var iconURL: URL?
    var articles: [ArticleData]
}

nonisolated struct ArticleData: Sendable {
    var guid: String
    var title: String
    var author: String?
    var publishedAt: Date
    var url: URL
    var summary: String?
    /// Full HTML body when the feed exposes it (`<content:encoded>`,
    /// Atom `<content type="html">`, or JSON Feed `content_html`).
    /// Phase 1's FeedFulltextAnalyzer reads this to skip web fetching when
    /// the feed already ships the article body.
    var contentEncoded: String? = nil
    var imageURL: URL?
}

enum RSSError: LocalizedError {
    case parsingFailed
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .parsingFailed:
            return String(localized: "Konnte den Feed nicht verarbeiten")
        case .invalidURL:
            return String(localized: "Ungültige Feed-URL")
        }
    }
}
