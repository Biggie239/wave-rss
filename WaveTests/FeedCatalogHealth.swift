import Foundation
@testable import Wave

/// Rules for the recommended-feed catalog check (F-018). Pure, so the rules
/// themselves are covered by ordinary offline tests; the networked run lives
/// in `FeedCatalogLiveCheckTests`.
enum FeedCatalogHealth {
    static let minimumArticles = 5
    static let maximumAgeInDays = 30

    enum Outcome {
        case unreachable(String)
        case httpStatus(Int)
        case unreadable
        case parsed(RSSFeedData)
    }

    enum Problem: Equatable, CustomStringConvertible {
        case invalidURL
        case notHTTPS
        case duplicate
        case unreachable(String)
        case httpStatus(Int)
        case unreadable
        case tooFewArticles(Int)
        case stale(days: Int)

        var description: String {
            switch self {
            case .invalidURL: "Adresse ist ungültig"
            case .notHTTPS: "Adresse ist nicht HTTPS"
            case .duplicate: "Adresse steht mehrfach in der Liste"
            case .unreachable(let reason): "nicht erreichbar (\(reason))"
            case .httpStatus(let code): "Server antwortet mit \(code)"
            case .unreadable: "lässt sich nicht als Feed einlesen"
            case .tooFewArticles(let count): "nur \(count) Artikel"
            case .stale(let days): "neuester Artikel ist \(days) Tage alt"
            }
        }
    }

    /// Problems visible from the address alone, before any request.
    static func addressProblems(for urlString: String, allURLStrings: [String]) -> [Problem] {
        guard let url = URL(string: urlString), url.host() != nil else { return [.invalidURL] }
        var problems: [Problem] = []
        if url.scheme?.lowercased() != "https" { problems.append(.notHTTPS) }
        // Same identity rule as subscribing in the app, so the check and
        // the app cannot disagree about what "the same feed" is.
        let key = FeedSubscriptionService.canonicalFeedURLKey(url)
        let sameFeed = allURLStrings.filter { other in
            URL(string: other).map(FeedSubscriptionService.canonicalFeedURLKey) == key
        }
        if sameFeed.count > 1 { problems.append(.duplicate) }
        return problems
    }

    static func contentProblems(for outcome: Outcome, now: Date = Date()) -> [Problem] {
        switch outcome {
        case .unreachable(let reason):
            return [.unreachable(reason)]
        case .httpStatus(let code):
            return [.httpStatus(code)]
        case .unreadable:
            return [.unreadable]
        case .parsed(let feed):
            guard feed.articles.count >= minimumArticles else {
                return [.tooFewArticles(feed.articles.count)]
            }
            // Feeds without dates fall back to "now" in the parser and pass.
            let newest = feed.articles.map(\.publishedAt).max() ?? now
            let age = now.timeIntervalSince(newest)
            return age > Double(maximumAgeInDays) * 86400 ? [.stale(days: Int(age / 86400))] : []
        }
    }
}
