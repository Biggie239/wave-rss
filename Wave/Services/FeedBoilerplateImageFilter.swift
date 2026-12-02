import Foundation

/// Feed-wide boilerplate-image detection. An image that appears identically
/// across many articles of the same feed (e.g. GoogleWatchBlog's
/// "Als bevorzugte Quelle auf Google" banner — 15 of 15 items) is publisher
/// chrome, not article artwork, and must not be chosen as a card preview.
///
/// Generic backstop alongside `ImageFiltering`'s named deny list: catches
/// recurring banners we have not enumerated by filename.
nonisolated enum FeedBoilerplateImageFilter {

    /// Canonical dedup key for an image URL: fragment dropped, only known
    /// cache-buster / resize query params removed (the rest kept and sorted),
    /// scheme folded to `https` (so a mixed-content `http`/`https` pair for
    /// the same asset collapses), a single trailing slash trimmed, and the
    /// whole thing lowercased. Tuned for the within-feed case where the same
    /// banner is emitted repeatedly; it does not attempt full RFC-3986
    /// canonicalization (ports, percent-encoding case).
    ///
    /// The query is filtered, not dropped wholesale: proxy / CDN feeds carry
    /// the real image identity *in* the query (e.g. `?url=article-1.jpg`), so
    /// stripping it entirely would collapse every distinct hero to one key
    /// and falsely flag them all as boilerplate.
    static func normalized(_ url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        if let items = components?.queryItems {
            let kept = items.filter { !cacheBusterQueryKeys.contains($0.name.lowercased()) }
            components?.queryItems = kept.isEmpty
                ? nil
                : kept.sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        }
        if components?.scheme?.lowercased() == "http" {
            components?.scheme = "https"
        }
        var absolute = (components?.url ?? url).absoluteString.lowercased()
        if absolute.count > 1, absolute.hasSuffix("/") {
            absolute.removeLast()
        }
        return absolute
    }

    /// Query keys that only cache-bust or resize — safe to drop from the
    /// dedup key. Identity-bearing keys (e.g. `url` on image proxies) are kept.
    private static let cacheBusterQueryKeys: Set<String> = [
        "ssl", "w", "h", "width", "height", "resize", "fit", "crop",
        "quality", "q", "v", "ver", "version", "cache", "cb"
    ]

    /// Normalized URLs that recur across the feed often enough to be publisher
    /// chrome. Only applies when the feed has at least `minArticles` items.
    ///
    /// The recurrence bar is the larger of an absolute floor (`minOccurrences`)
    /// and a share of the feed (`minFraction`). A banner is emitted on
    /// essentially every article, whereas legitimately shared artwork — a
    /// multi-part story, a handful of event posts — recurs across only a few;
    /// scaling the bar with feed size keeps a flat count from misflagging
    /// those shared heroes in a large feed.
    static func boilerplateNormalizedURLs(
        in candidateLists: [[URL]],
        minArticles: Int = 5,
        minOccurrences: Int = 3,
        minFraction: Double = 0.5
    ) -> Set<String> {
        guard candidateLists.count >= minArticles else { return [] }
        let proportional = Int((Double(candidateLists.count) * minFraction).rounded(.up))
        let threshold = max(minOccurrences, proportional)
        var counts: [String: Int] = [:]
        for list in candidateLists {
            for normalized in Set(list.map(normalized(_:))) {
                counts[normalized, default: 0] += 1
            }
        }
        return Set(counts.filter { $0.value >= threshold }.keys)
    }

    /// First candidate that is not feed boilerplate; if every candidate is
    /// boilerplate, fall back to the first (better a repeated image than a
    /// blank card); `nil` when there are no candidates.
    static func pick(from candidates: [URL], boilerplate: Set<String>) -> URL? {
        candidates.first { !boilerplate.contains(normalized($0)) } ?? candidates.first
    }
}
