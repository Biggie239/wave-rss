import Foundation
import OSLog
import SwiftData

/// Builds, restores and holds the current Daily Digest edition.
@MainActor
@Observable
final class DailyDigestModel {
    private(set) var edition: DailyDigestEdition?
    private(set) var source: DailyDigestSource = .all
    private(set) var hasLoaded = false
    private var articlesByID: [UUID: Article] = [:]
    private var feedsByID: [UUID: RSSFeed] = [:]

    @ObservationIgnored private let store: DailyDigestStore

    init(store: DailyDigestStore? = nil) {
        self.store = store ?? DailyDigestStore()
    }

    nonisolated deinit {}

    // MARK: - Reading

    func article(_ id: UUID) -> Article? { articlesByID[id] }

    func articles(_ ids: [UUID]) -> [Article] { ids.compactMap { articlesByID[$0] } }

    func feed(for article: Article) -> RSSFeed? { article.feedID.flatMap { feedsByID[$0] } }

    /// Reads `isRead` on every article, so the closing section follows
    /// articles opened from the edition.
    var unreadCount: Int {
        guard let edition else { return 0 }
        return edition.layout.articleIDs.reduce(into: 0) { count, id in
            if articlesByID[id]?.isRead == false { count += 1 }
        }
    }

    // MARK: - Loading

    /// Restores the stored edition when it still fits, otherwise builds one.
    func load(context: ModelContext, feeds: [RSSFeed], now: Date = Date()) {
        feedsByID = Dictionary(feeds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        source = store.source.sanitized(folderIDsWithFeeds: Set(feeds.compactMap { $0.folder?.id }))

        // An empty edition is not worth keeping: new articles may have arrived.
        if let stored = store.loadEdition(), stored.source == source, !stored.isStale(now: now), !stored.layout.isEmpty,
           restore(stored, context: context) {
            hasLoaded = true
            return
        }
        rebuild(context: context, now: now)
        hasLoaded = true
    }

    func setSource(_ newSource: DailyDigestSource, context: ModelContext, now: Date = Date()) {
        guard newSource != source else { return }
        source = newSource
        store.source = newSource
        rebuild(context: context, now: now)
    }

    /// Builds a fresh edition from the unread articles of the last 24 hours.
    func rebuild(context: ModelContext, now: Date = Date()) {
        guard let fetched = fetchCandidates(context: context, now: now) else {
            // A failed read is not "nothing new": show the empty page, but
            // keep nothing, so the next opening tries again.
            articlesByID = [:]
            edition = DailyDigestEdition(createdAt: now, source: source, layout: .empty, sourceCount: 0)
            return
        }
        let candidates = fetched.map {
            DailyDigestCandidate(id: $0.id, feedID: $0.feedID, publishedAt: $0.publishedAt, hasImage: $0.imageURL != nil)
        }
        let selected = DailyDigestComposer.select(candidates)
        let selectedIDs = Set(selected.map(\.id))
        articlesByID = Dictionary(
            fetched.filter { selectedIDs.contains($0.id) }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let built = DailyDigestEdition(
            createdAt: now,
            source: source,
            layout: DailyDigestComposer.layout(for: selected),
            sourceCount: Set(selected.map(\.feedID)).count
        )
        edition = built
        store.save(built)
    }

    func markAllAsRead(context: ModelContext) {
        guard let edition else { return }
        let unread = articles(edition.layout.articleIDs).filter { !$0.isRead }
        guard !unread.isEmpty else { return }
        do {
            // Canonical write path: keeps the per-feed unread counters honest.
            try FeedManager(modelContext: context).markAsReadBatch(unread)
        } catch {
            Logger.feed.error("Daily Digest could not mark articles as read: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Private

    /// Returns `false` when the stored edition is of no use any more: the
    /// read failed, or every article it pointed to is gone. The caller then
    /// builds a fresh one instead of showing an empty page for a day.
    private func restore(_ stored: DailyDigestEdition, context: ModelContext) -> Bool {
        let ids = stored.layout.articleIDs
        var descriptor = FetchDescriptor<Article>(predicate: #Predicate<Article> { ids.contains($0.id) })
        descriptor.limitToListProperties()
        guard let fetched = fetch(descriptor, context: context) else { return false }
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var restored = stored
        restored.layout = stored.layout.keeping(Set(byID.keys))
        guard !restored.layout.isEmpty else { return false }
        articlesByID = byID
        edition = restored
        if restored != stored {
            store.save(restored)
        }
        return true
    }

    /// Unread articles of the last 24 hours, read feed by feed. Source and
    /// time limits apply inside each fetch, so neither a busy feed nor
    /// articles outside the chosen source can push eligible ones out before
    /// the composer takes its turns. A feed can never place more than
    /// `maxArticles`, so that is all each fetch needs to return.
    /// `nil` means a read failed.
    private func fetchCandidates(context: ModelContext, now: Date) -> [Article]? {
        let cutoff = now.addingTimeInterval(-DailyDigestComposer.window)
        // Feeds that stamp articles in the future would otherwise lead every edition.
        let latestPlausible = now.addingTimeInterval(60 * 60)
        let filter = source.homeFilter

        var feedIDs: [UUID?] = feedsByID.values
            .filter { filter.isArticleVisible(articleFeedID: $0.id, feed: $0) }
            .map(\.id)
        if filter.isArticleVisible(articleFeedID: nil, feed: nil) {
            feedIDs.append(nil)
        }

        var collected: [Article] = []
        for feedID in feedIDs {
            var descriptor = FetchDescriptor<Article>(
                predicate: #Predicate<Article> {
                    !$0.isRead && $0.feedID == feedID && $0.publishedAt >= cutoff && $0.publishedAt <= latestPlausible
                },
                sortBy: [SortDescriptor(\.publishedAt, order: .reverse)]
            )
            descriptor.fetchLimit = DailyDigestComposer.maxArticles
            descriptor.limitToListProperties()
            guard let fetched = fetch(descriptor, context: context) else { return nil }
            collected.append(contentsOf: fetched)
        }

        // Same story from two feeds: keep the newer copy.
        collected.sort { $0.publishedAt > $1.publishedAt }
        var seen = Set<String>()
        return collected.filter { article in
            seen.insert(ArticleDedupKey.key(guid: article.guid, url: article.url, title: article.title)).inserted
        }
    }

    private func fetch(_ descriptor: FetchDescriptor<Article>, context: ModelContext) -> [Article]? {
        do {
            return try context.fetch(descriptor)
        } catch {
            Logger.feed.error("Daily Digest fetch failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
