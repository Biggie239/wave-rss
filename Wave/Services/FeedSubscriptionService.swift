import Foundation
import SwiftData
import os

/// Subscription-flow extract from `FeedManager` — the second
/// incremental step of the audit's modularisation roadmap (after
/// `FolderService`). Owns the **fetch → parse → autodiscover →
/// persist** pipeline for a new feed subscription, plus the
/// HTTPS-migration path that runs once on app launch for legacy
/// users.
///
/// `FeedManager.addFeed` and `FeedManager.migrateLegacyHTTPFeedsToHTTPS`
/// continue to be the public API surface — they forward into this
/// service so existing call sites (WaveApp launch hook, AddFeedView,
/// FeedImportRouter consumers) don't need to change.
///
/// **Out of scope for this service** (intentionally still on
/// `FeedManager`):
/// - Favicon fetch — already its own service (`FaviconFetcher`)
/// - Article image prefetch — `FeedManager.prefetchArticleImages`
/// - Background extraction / OG-image fallback — same
/// - Refresh of existing subscriptions — covered by Phase 3 of the
///   modularisation roadmap (`FeedRefreshService`, future PR)
///
/// The shape of the public method intentionally returns enough
/// metadata (feed + created articles + feed-declared icon URL) for
/// the caller to wire the post-subscription side-effects without
/// the service needing to know about them.
@MainActor
final class FeedSubscriptionService {

    // MARK: - Dependencies

    private let modelContext: ModelContext
    private let parser: RSSParser
    private let urlSession: URLSession

    init(
        modelContext: ModelContext,
        parser: RSSParser = RSSParser(),
        urlSession: URLSession = HTTPSEnforcingURLSession.shared
    ) {
        self.modelContext = modelContext
        self.parser = parser
        self.urlSession = urlSession
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional.
    nonisolated deinit { }

    // MARK: - HTTPS upgrade

    /// Upgrades an `http://` URL to `https://`, leaving HTTPS URLs
    /// (or anything non-http like `feed:`) unchanged. Pure helper —
    /// callable from any actor.
    nonisolated static func upgradedToHTTPS(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http" else { return nil }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = "https"
        return components.url
    }

    /// Canonical comparison key for feed URL dedup (scheme/host case,
    /// trailing slash, fragment stripped). Shared with subscribe + intents.
    nonisolated static func canonicalFeedURLKey(_ url: URL) -> String {
        let upgraded = upgradedToHTTPS(url) ?? url
        guard var components = URLComponents(url: upgraded, resolvingAgainstBaseURL: false) else {
            return upgraded.absoluteString.lowercased()
        }
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        components.fragment = nil
        let path = components.path
        if path.count > 1, path.hasSuffix("/") {
            components.path = String(path.dropLast())
        }
        return (components.url ?? upgraded).absoluteString
    }

    // MARK: - Subscribe

    /// Result of a successful subscription. The caller (typically
    /// `FeedManager.addFeed`) drives the post-subscription side-
    /// effects — favicon fetch, article-image prefetch — using the
    /// returned values.
    struct SubscriptionResult {
        let feed: RSSFeed
        let createdArticles: [Article]
        /// Feed-declared icon URL (RSS `<image><url>` or Atom
        /// `<icon>` / `<logo>`). `FaviconFetcher` prefers this over
        /// scraping the publisher's HTML.
        let feedIconURL: URL?
        /// `true` when an existing feed was reused (URL dedup).
        let wasExisting: Bool
    }

    /// Fetches `url`, parses the response, retries via RSS-
    /// autodiscovery if the response was HTML rather than feed XML,
    /// then persists a new `RSSFeed` plus its `Article` rows.
    /// Existing feeds with the same canonical URL are returned as-is
    /// (no second insert — F-002 / returning-user seeding safety).
    func subscribe(to url: URL, folder: Folder? = nil) async throws -> SubscriptionResult {
        // ATS-block: never even attempt the plain-HTTP fetch. Upgrade
        // first so new subscriptions never enter the database with an
        // `http://` URL.
        let normalizedURL = Self.upgradedToHTTPS(url) ?? url

        if let existing = try findExistingFeed(matching: normalizedURL) {
            return SubscriptionResult(
                feed: existing,
                createdArticles: [],
                feedIconURL: existing.faviconURL,
                wasExisting: true
            )
        }

        let (data, response) = try await urlSession.data(from: normalizedURL)

        var feedURL = normalizedURL
        var feedData: RSSFeedData

        do {
            feedData = try await parser.parseOffMain(data: data, feedURL: normalizedURL)
        } catch is CancellationError {
            // Keep this distinct from the parse-failure `catch` below.
            // Cancellation must not start RSS autodiscovery.
            throw CancellationError()
        } catch {
            Logger.feed.info("Direct parse failed for \(normalizedURL.absoluteString), attempting autodiscovery")
            // If parsing fails, check if the response is HTML and try autodiscovery.
            if Self.isHTMLResponse(data: data, response: response) {
                if let discoveredURL = Self.discoverRSSFeed(in: data, baseURL: normalizedURL) {
                    if let existing = try findExistingFeed(matching: discoveredURL) {
                        return SubscriptionResult(
                            feed: existing,
                            createdArticles: [],
                            feedIconURL: existing.faviconURL,
                            wasExisting: true
                        )
                    }
                    let (retryData, _) = try await urlSession.data(from: discoveredURL)
                    feedData = try await parser.parseOffMain(data: retryData, feedURL: discoveredURL)
                    feedURL = discoveredURL
                } else {
                    throw FeedError.autodiscoveryFailed(originalURL: normalizedURL)
                }
            } else {
                throw error
            }
        }

        // Second look after autodiscovery resolved the final feed URL.
        if let existing = try findExistingFeed(matching: feedURL) {
            return SubscriptionResult(
                feed: existing,
                createdArticles: [],
                feedIconURL: existing.faviconURL,
                wasExisting: true
            )
        }

        let feed = RSSFeed(title: feedData.title, url: feedURL, siteURL: feedData.siteURL, folder: folder)
        feed.lastFetchDate = Date()
        modelContext.insert(feed)

        // Cross-feed dedup at ingest (PR #7). Adding a second feed that
        // republishes the same articles (e.g. Tagesschau alongside
        // Sportschau) would otherwise seed two Article rows whose
        // read-state can't be synchronised. Build the existing-key
        // set from every article in the store, not just this feed's,
        // and skip any incoming article whose canonical key already
        // exists.
        let allExisting = (try? modelContext.fetch(FetchDescriptor<Article>())) ?? []
        var existingKeys = Set(allExisting.map {
            ArticleDedupKey.key(guid: $0.guid, url: $0.url, title: $0.title)
        })

        var createdArticles: [Article] = []
        createdArticles.reserveCapacity(feedData.articles.count)
        for articleData in feedData.articles {
            let key = ArticleDedupKey.key(
                guid: articleData.guid,
                url: articleData.url,
                title: articleData.title
            )
            guard existingKeys.insert(key).inserted else { continue }

            let article = Article(
                guid: articleData.guid,
                title: articleData.title,
                author: articleData.author,
                publishedAt: articleData.publishedAt,
                url: articleData.url,
                summary: articleData.summary,
                contentEncoded: articleData.contentEncoded,
                feedID: feed.id
            )
            article.imageURL = articleData.imageURL
            modelContext.insert(article)
            createdArticles.append(article)
        }

        FeedLocalUnread.set(createdArticles.count, for: feed.id, in: modelContext)
        try modelContext.save()

        return SubscriptionResult(
            feed: feed,
            createdArticles: createdArticles,
            feedIconURL: feedData.iconURL,
            wasExisting: false
        )
    }

    /// Finds a stored feed whose canonical URL key matches `url`.
    private func findExistingFeed(matching url: URL) throws -> RSSFeed? {
        let target = Self.canonicalFeedURLKey(url)
        let feeds = try modelContext.fetch(FetchDescriptor<RSSFeed>())
        return feeds.first { Self.canonicalFeedURLKey($0.url) == target }
    }

    // MARK: - HTTPS-migration (one-shot, idempotent)

    /// Scans every stored feed and upgrades any `http://` URL to
    /// `https://`. Called at app launch for users coming from older
    /// builds where ATS hardening hadn't landed. Idempotent —
    /// subsequent calls are no-ops once all feeds are HTTPS.
    /// Returns the count of feeds whose URL changed.
    @discardableResult
    func migrateLegacyHTTPFeedsToHTTPS() -> Int {
        let feeds = (try? modelContext.fetch(FetchDescriptor<RSSFeed>())) ?? []
        var migrated = 0
        for feed in feeds {
            if let upgraded = Self.upgradedToHTTPS(feed.url), upgraded != feed.url {
                Logger.feed.info("Migrating feed URL to HTTPS: \(feed.title, privacy: .public): \(feed.url.absoluteString, privacy: .public) → \(upgraded.absoluteString, privacy: .public)")
                feed.url = upgraded
                migrated += 1
            }
            if let siteURL = feed.siteURL,
               let upgradedSite = Self.upgradedToHTTPS(siteURL),
               upgradedSite != siteURL {
                feed.siteURL = upgradedSite
            }
        }
        if migrated > 0 {
            modelContext.save(.background, "https migration")
        }
        return migrated
    }

    // MARK: - HTML / autodiscovery helpers

    /// Returns `true` when the response payload looks like an HTML
    /// page rather than feed XML — the trigger for autodiscovery.
    /// `nonisolated static` so it's testable from any actor without
    /// needing a `ModelContext`.
    nonisolated static func isHTMLResponse(data: Data, response: URLResponse) -> Bool {
        if let httpResponse = response as? HTTPURLResponse,
           let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type"),
           contentType.contains("text/html") {
            return true
        }

        guard let content = String(data: data.prefix(Constants.Limits.htmlDetectionBytes), encoding: .utf8)?.lowercased() else {
            return false
        }
        return content.contains("<!doctype html") ||
               content.contains("<html") ||
               (content.contains("<head") && content.contains("<body"))
    }

    /// RSS / Atom autodiscovery: parses an HTML page for
    /// `<link rel="alternate" type="application/rss+xml">` (or
    /// the Atom equivalent) and returns the resolved feed URL.
    /// Falls back to a list of conventional feed paths if no
    /// `<link>` tag is found. Pure helper — testable.
    nonisolated static func discoverRSSFeed(in data: Data, baseURL: URL) -> URL? {
        guard let html = String(data: data, encoding: .utf8) else { return nil }

        // Both attribute orderings; quote-style flexibility for
        // single- and double-quoted values.
        let patterns = [
            "<link[^>]+type=[\"']application/rss\\+xml[\"'][^>]+href=[\"']([^\"']+)[\"']",
            "<link[^>]+href=[\"']([^\"']+)[\"'][^>]+type=[\"']application/rss\\+xml[\"']",
            "<link[^>]+type=[\"']application/atom\\+xml[\"'][^>]+href=[\"']([^\"']+)[\"']",
            "<link[^>]+href=[\"']([^\"']+)[\"'][^>]+type=[\"']application/atom\\+xml[\"']"
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: html) {
                let href = String(html[range])
                if let feedURL = URL(string: href, relativeTo: baseURL)?.absoluteURL {
                    return feedURL
                }
            }
        }

        // Fallback: try common conventional paths. We don't validate
        // them here (no extra round-trip on the autodiscovery hot
        // path); the caller will fail loudly if the path doesn't
        // resolve to a feed.
        let commonPaths = ["/feed", "/rss", "/feed.xml", "/rss.xml", "/atom.xml", "/feed/", "/rss/"]
        for path in commonPaths {
            if let feedURL = URL(string: path, relativeTo: baseURL) {
                return feedURL
            }
        }

        return nil
    }
}
