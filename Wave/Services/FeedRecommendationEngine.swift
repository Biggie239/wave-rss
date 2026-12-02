import Foundation

struct FeedRecommendationEngine {

    func recommendations(
        profile: ReadingProfile,
        subscribedFeedURLs: Set<String>,
        limit: Int = 10
    ) -> [RecommendedFeed] {
        let normalisedSubscriptions = Self.normalisedKeys(from: subscribedFeedURLs)
        let allCategories = FeedRecommendationService.loadRecommendations()
        let weights = profile.categoryWeights

        var scored: [(feed: RecommendedFeed, score: Double)] = []
        for category in allCategories {
            let weight = weights[category.name] ?? 0.1
            for feed in category.feeds {
                guard !normalisedSubscriptions.contains(Self.normalisedKey(from: feed.url)) else { continue }
                scored.append((feed: feed, score: weight))
            }
        }

        return scored.sorted { $0.score > $1.score }
            .prefix(limit)
            .map(\.feed)
    }

    #if DEBUG
    /// True when launched with the demo seed argument, so screenshots of the
    /// Discover row match from install to install. DEBUG only.
    nonisolated static func usesStableDemoOrder(arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains(DemoSeeder.launchArgument)
    }

    nonisolated static var usesStableDemoOrder: Bool { usesStableDemoOrder() }
    #endif

    /// Two not yet subscribed feeds per category, categories in catalog
    /// order. Deterministic; `freshRecommendations` decides the order.
    func freshCandidates(subscribedFeedURLs: Set<String>) -> [RecommendedFeed] {
        let normalisedSubscriptions = Self.normalisedKeys(from: subscribedFeedURLs)
        var picks: [RecommendedFeed] = []
        for category in FeedRecommendationService.loadRecommendations() {
            let available = category.feeds.filter {
                !normalisedSubscriptions.contains(Self.normalisedKey(from: $0.url))
            }
            picks.append(contentsOf: available.prefix(2))
        }
        return picks
    }

    /// Random pick. Only a DEBUG build launched with the demo seed keeps the
    /// catalog order (B-085); the decision itself is compiled out of Release.
    func freshRecommendations(subscribedFeedURLs: Set<String>, limit: Int = 10) -> [RecommendedFeed] {
        let candidates = freshCandidates(subscribedFeedURLs: subscribedFeedURLs)
        #if DEBUG
        if Self.usesStableDemoOrder {
            return Array(candidates.prefix(limit))
        }
        #endif
        return Array(candidates.shuffled().prefix(limit))
    }

    // MARK: - URL Normalisation

    /// Returns a comparison key that ignores cosmetic differences between
    /// otherwise-identical feed URLs:
    /// - scheme (`http://` vs `https://`) — relevant since the
    ///   ATS-driven HTTPS auto-upgrade now rewrites stored feed URLs
    ///   in place. Without this normalisation a recommendation served
    ///   over `http://` would still surface even after the user
    ///   subscribed via `https://`
    /// - leading `www.` host prefix
    /// - trailing slash on the path
    /// - case differences in scheme/host
    nonisolated static func normalisedKey(from urlString: String) -> String {
        guard var components = URLComponents(string: urlString) else {
            return urlString.lowercased()
        }
        components.scheme = nil
        components.user = nil
        components.password = nil
        components.port = nil
        if var host = components.host?.lowercased() {
            if host.hasPrefix("www.") {
                host.removeFirst(4)
            }
            components.host = host
        }
        var path = components.path
        if path.hasSuffix("/") && path.count > 1 {
            path.removeLast()
        }
        components.path = path
        // `URLComponents.string` of a scheme-stripped URL still includes
        // `//` if a host was set. Trim it for a clean key.
        let raw = components.string ?? urlString
        return raw.replacingOccurrences(of: "//", with: "", options: .anchored)
            .lowercased()
    }

    nonisolated static func normalisedKeys(from urls: Set<String>) -> Set<String> {
        Set(urls.map(normalisedKey(from:)))
    }
}
