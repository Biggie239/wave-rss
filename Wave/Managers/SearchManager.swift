import Foundation
import SwiftData
import Observation
import os
import os.signpost

// MARK: - Search Manager

@Observable
@MainActor
class SearchManager {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional.
    nonisolated deinit { }

    // MARK: - Search

    /// Async-aware full-text search. Heavy string-containment filtering
    /// runs in a `Task.detached` (off the UI actor) on snapshot value
    /// types — `ModelContext` and SwiftData objects stay on the main
    /// actor where they were constructed. Final result rehydrates the
    /// matched articles back to live SwiftData objects via UUID lookup
    /// so callers continue to receive `SearchResult` with concrete
    /// `Article` references.
    ///
    /// ## Two-phase SQL (2026-09 perf audit P0)
    ///
    /// Step 1a — **light** `#Predicate` on title / summary / author only,
    /// with `propertiesToFetch` excluding `fullContent`, so first-keystroke
    /// searches do not materialise ~100 KB blobs on the main actor.
    ///
    /// Step 1b — **fullContent** `#Predicate` alone, again without loading
    /// the blob into snapshots. Candidates are marked
    /// `matchedFullContentInSQL` and accepted in `filterAndScore` without
    /// an in-memory re-narrow of the blob. Trade-off: fullContent-only
    /// matches follow SQL `localizedStandardContains` (case + diacritic
    /// insensitive) instead of legacy diacritic-sensitive byte matching.
    /// Title / summary / author keep the legacy re-narrow.
    ///
    /// Match logic and filter behaviour for light fields remain
    /// byte-for-byte identical to the previous implementation — UI
    /// semantics (`titleMatches` / `summaryMatches` highlight ranges,
    /// `prefix(200)` cap, filter precedence) preserved.
    func search(query: String, filters: SearchFilters? = nil) async -> [SearchResult] {
        let signpostID = PerformanceSignpost.signposter.makeSignpostID()
        let signpostState = PerformanceSignpost.signposter.beginInterval("SearchFullContent", id: signpostID)
        defer { PerformanceSignpost.signposter.endInterval("SearchFullContent", signpostState) }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lowercaseQuery = trimmed.lowercased()
        let resolvedFilters = filters ?? SearchFilters()

        // Step 1 (main actor): fetch + snapshot.
        let allFeeds = (try? modelContext.fetch(FetchDescriptor<RSSFeed>())) ?? []
        let feedByID = Dictionary(uniqueKeysWithValues: allFeeds.map { ($0.id, $0) })

        // The feed snapshot carries every filter dimension because, as
        // documented below, none of them survive both the SwiftData
        // `#Predicate` macro's type-check budget AND its SQL-pushdown
        // surface when combined with the text OR.
        let feedSnapshot = FeedSearchSnapshot(allFeeds: allFeeds, filters: resolvedFilters)

        // Shared sort + property set for both SQL phases. Omitting
        // `fullContent` keeps blob bytes out of the main-actor materialisation
        // path (same pattern as `FeedRefreshService` key scans).
        let articleSort = [SortDescriptor(\Article.publishedAt, order: .reverse)]

        // Phase A — light text columns only.
        //
        // Matcher: `localizedStandardContains` is broader than legacy
        // `.lowercased().contains` (also diacritic-insensitive). That is
        // intentional — SQL shrinks candidates; `filterAndScore` re-narrows
        // light fields to byte-identical legacy semantics.
        //
        // Optional form `flatMap { ... } ?? false` is required for SQL
        // pushdown on optional strings (see prior PR #20 notes).
        //
        // Secondary filters stay out of `#Predicate` (type-check budget on
        // iOS 26) and run in `filterAndScore`. No `fetchLimit` — avoids
        // publishedAt truncation dropping filter-relevant rows.
        var lightDescriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { article in
                article.title.localizedStandardContains(trimmed) ||
                (article.summary.flatMap { $0.localizedStandardContains(trimmed) } ?? false) ||
                (article.author.flatMap { $0.localizedStandardContains(trimmed) } ?? false)
            },
            sortBy: articleSort
        )
        // Omit `fullContent` so first-keystroke materialisation stays light.
        lightDescriptor.propertiesToFetch = [
            \Article.id, \Article.title, \Article.summary, \Article.author,
            \Article.isRead, \Article.isStarred, \Article.isDownloaded,
            \Article.publishedAt, \Article.feedID
        ]
        let lightArticles = (try? modelContext.fetch(lightDescriptor)) ?? []

        // Phase B — fullContent SQL candidates (no blob in snapshot).
        var fullContentDescriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { article in
                article.fullContent.flatMap { $0.localizedStandardContains(trimmed) } ?? false
            },
            sortBy: articleSort
        )
        fullContentDescriptor.propertiesToFetch = [
            \Article.id, \Article.title, \Article.summary, \Article.author,
            \Article.isRead, \Article.isStarred, \Article.isDownloaded,
            \Article.publishedAt, \Article.feedID
        ]
        let fullContentArticles = (try? modelContext.fetch(fullContentDescriptor)) ?? []

        // Union by article ID: overlapping rows keep light fields AND the
        // fullContent SQL flag. Skipping phase-B duplicates hid real
        // fullContent hits when light SQL was a diacritic false positive
        // (e.g. title "Café" + query "cafe"). Then sort globally so
        // `prefix(200)` sees newest-first across both phases.
        let lightSnapshots = lightArticles.map {
            ArticleSearchSnapshot(from: $0, includeFullContent: false)
        }
        let fullContentSnapshots = fullContentArticles.map {
            ArticleSearchSnapshot(
                from: $0,
                includeFullContent: false,
                matchedFullContentInSQL: true
            )
        }
        let snapshots = Self.mergeCandidateSnapshots(
            light: lightSnapshots,
            fullContentMatched: fullContentSnapshots
        )

        // Step 2 (detached): re-narrow light fields + secondary filters + highlights.
        let detached = await Task.detached(priority: .userInitiated) {
            SearchManager.filterAndScore(
                snapshots: snapshots,
                lowercaseQuery: lowercaseQuery,
                feedSnapshot: feedSnapshot
            )
        }.value

        // Step 3 (main actor): rehydrate to live SwiftData objects.
        var articleByID = Dictionary(uniqueKeysWithValues: lightArticles.map { ($0.id, $0) })
        for article in fullContentArticles {
            articleByID[article.id] = article
        }
        return detached.compactMap { detachedResult -> SearchResult? in
            guard let article = articleByID[detachedResult.articleID] else { return nil }
            return SearchResult(
                article: article,
                feed: article.feedID.flatMap { feedByID[$0] },
                titleMatches: detachedResult.titleMatches,
                summaryMatches: detachedResult.summaryMatches
            )
        }
    }

    /// Pure filter + match-range computation — no SwiftData / UI state,
    /// runs on a background priority. Exposed `internal` for unit testing
    /// the match logic deterministically without spinning a `ModelContext`.
    ///
    /// Two roles:
    /// 1. Re-narrow the SQL `localizedStandardContains` candidate set to
    ///    byte-identical legacy text-match semantics (case-insensitive,
    ///    diacritic-SENSITIVE).
    /// 2. Apply every secondary filter dimension (feed / folder / read-
    ///    status / starred / downloaded / date-range). See the comment in
    ///    `search(query:filters:)` for why these can't be pushed into the
    ///    SQL `#Predicate` on iOS 26.
    /// Unions light + fullContent SQL candidate snapshots by article ID.
    /// Overlapping IDs keep `matchedFullContentInSQL = true` (OR). Result is
    /// sorted newest-first so `filterAndScore`'s `prefix(200)` preserves
    /// global published-date order across both phases.
    nonisolated static func mergeCandidateSnapshots(
        light: [ArticleSearchSnapshot],
        fullContentMatched: [ArticleSearchSnapshot]
    ) -> [ArticleSearchSnapshot] {
        var byID = Dictionary(uniqueKeysWithValues: light.map { ($0.articleID, $0) })
        for snap in fullContentMatched {
            if let existing = byID[snap.articleID] {
                byID[snap.articleID] = existing.markingFullContentSQLMatch()
            } else {
                byID[snap.articleID] = snap
            }
        }
        return byID.values.sorted { lhs, rhs in
            if lhs.publishedAt != rhs.publishedAt {
                return lhs.publishedAt > rhs.publishedAt
            }
            return lhs.articleID.uuidString < rhs.articleID.uuidString
        }
    }

    nonisolated static func filterAndScore(
        snapshots: [ArticleSearchSnapshot],
        lowercaseQuery: String,
        feedSnapshot: FeedSearchSnapshot
    ) -> [DetachedSearchResult] {
        // 1) Re-narrow SQL candidate set to legacy bytewise text-match
        //    semantics (case-insensitive, diacritic-SENSITIVE).
        var matched = snapshots.filter { snap in
            if snap.title.lowercased().contains(lowercaseQuery) { return true }
            if let summary = snap.summary,
               summary.lowercased().contains(lowercaseQuery) { return true }
            if snap.matchedFullContentInSQL { return true }
            if let fullContent = snap.fullContent,
               fullContent.lowercased().contains(lowercaseQuery) { return true }
            if let author = snap.author,
               author.lowercased().contains(lowercaseQuery) { return true }
            return false
        }

        // 2) Apply all secondary filters in the legacy order so the
        //    `prefix(200)` cap below sees the same residual set.
        if let feedID = feedSnapshot.feedFilterID {
            matched = matched.filter { $0.feedID == feedID }
        }

        if let folderFeedIDs = feedSnapshot.folderFeedIDs {
            matched = matched.filter { snap in
                guard let feedID = snap.feedID else { return false }
                return folderFeedIDs.contains(feedID)
            }
        }

        if let readStatus = feedSnapshot.readStatus {
            switch readStatus {
            case .read: matched = matched.filter { $0.isRead }
            case .unread: matched = matched.filter { !$0.isRead }
            case .all: break
            }
        }

        if feedSnapshot.starredOnly {
            matched = matched.filter { $0.isStarred }
        }

        if feedSnapshot.downloadedOnly {
            matched = matched.filter { $0.isDownloaded }
        }

        if let dateRange = feedSnapshot.dateRange {
            switch dateRange {
            case .today:
                let startOfDay = Calendar.current.startOfDay(for: Date())
                matched = matched.filter { $0.publishedAt >= startOfDay }
            case .thisWeek:
                let startOfWeek = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
                matched = matched.filter { $0.publishedAt >= startOfWeek }
            case .thisMonth:
                let startOfMonth = Calendar.current.date(byAdding: .month, value: -1, to: Date())!
                matched = matched.filter { $0.publishedAt >= startOfMonth }
            case .all: break
            }
        }

        // 3) Cap + compute highlight ranges.
        return matched.prefix(200).map { snap in
            DetachedSearchResult(
                articleID: snap.articleID,
                titleMatches: findMatches(in: snap.title, query: lowercaseQuery),
                summaryMatches: findMatches(in: snap.summary ?? "", query: lowercaseQuery)
            )
        }
    }

    nonisolated private static func findMatches(in text: String, query: String) -> [NSRange] {
        var matches: [NSRange] = []
        let lowercaseText = text.lowercased()
        var searchRange = lowercaseText.startIndex..<lowercaseText.endIndex

        while let range = lowercaseText.range(of: query, range: searchRange) {
            let nsRange = NSRange(range, in: lowercaseText)
            matches.append(nsRange)

            if range.upperBound < lowercaseText.endIndex {
                searchRange = range.upperBound..<lowercaseText.endIndex
            } else {
                break
            }
        }

        return matches
    }
}

// MARK: - Detached Snapshots (Sendable, no SwiftData ref)

/// Minimal value-type projection of `Article` so the heavy
/// string-containment filter can run on a background actor.
/// Opted out of default MainActor isolation so `mergeCandidateSnapshots`
/// / `filterAndScore` can rebuild and filter these values off the UI actor
/// without concurrency warnings (all stored properties are Sendable).
nonisolated struct ArticleSearchSnapshot: Sendable {
    let articleID: UUID
    let title: String
    let summary: String?
    let fullContent: String?
    /// When true, SQL already matched `fullContent` and the blob was not
    /// copied into this snapshot (perf path). `filterAndScore` treats this
    /// as a text hit without an in-memory fullContent re-narrow.
    let matchedFullContentInSQL: Bool
    let author: String?
    let isRead: Bool
    let isStarred: Bool
    let isDownloaded: Bool
    let publishedAt: Date
    let feedID: UUID?

    @MainActor
    init(
        from article: Article,
        includeFullContent: Bool = true,
        matchedFullContentInSQL: Bool = false
    ) {
        self.articleID = article.id
        self.title = article.title
        self.summary = article.summary
        self.fullContent = includeFullContent ? article.fullContent : nil
        self.matchedFullContentInSQL = matchedFullContentInSQL
        self.author = article.author
        self.isRead = article.isRead
        self.isStarred = article.isStarred
        self.isDownloaded = article.isDownloaded
        self.publishedAt = article.publishedAt
        self.feedID = article.feedID
    }

    /// Value-only initializer — usable from `nonisolated` merge/filter
    /// paths. Bypass `Article` so unit tests can drive `filterAndScore`
    /// deterministically.
    nonisolated init(
        articleID: UUID,
        title: String,
        summary: String? = nil,
        fullContent: String? = nil,
        matchedFullContentInSQL: Bool = false,
        author: String? = nil,
        isRead: Bool = false,
        isStarred: Bool = false,
        isDownloaded: Bool = false,
        publishedAt: Date = Date(),
        feedID: UUID? = nil
    ) {
        self.articleID = articleID
        self.title = title
        self.summary = summary
        self.fullContent = fullContent
        self.matchedFullContentInSQL = matchedFullContentInSQL
        self.author = author
        self.isRead = isRead
        self.isStarred = isStarred
        self.isDownloaded = isDownloaded
        self.publishedAt = publishedAt
        self.feedID = feedID
    }

    /// OR-s the fullContent SQL match flag without hopping to MainActor.
    nonisolated func markingFullContentSQLMatch() -> ArticleSearchSnapshot {
        ArticleSearchSnapshot(
            articleID: articleID,
            title: title,
            summary: summary,
            fullContent: fullContent,
            matchedFullContentInSQL: true,
            author: author,
            isRead: isRead,
            isStarred: isStarred,
            isDownloaded: isDownloaded,
            publishedAt: publishedAt,
            feedID: feedID
        )
    }
}

/// Pre-computed filter context for `filterAndScore` — folder→feedIDs
/// resolution happens once on the main actor, not per-article. Holds
/// every secondary filter dimension because none of them can be pushed
/// into the SQL `#Predicate` on iOS 26 (see the partial-pushdown comment
/// in `search(query:filters:)`).
struct FeedSearchSnapshot: Sendable {
    let feedFilterID: UUID?
    /// `nil` when no folder filter is active. Empty set when a folder
    /// is selected but contains no feeds (yields zero matches).
    let folderFeedIDs: Set<UUID>?
    let readStatus: SearchFilters.ReadStatus?
    let starredOnly: Bool
    let downloadedOnly: Bool
    let dateRange: SearchFilters.DateRange?

    @MainActor
    init(allFeeds: [RSSFeed], filters: SearchFilters) {
        self.feedFilterID = filters.feed?.id
        if let folder = filters.folder {
            self.folderFeedIDs = Set(allFeeds.compactMap { feed in
                feed.folder?.id == folder.id ? feed.id : nil
            })
        } else {
            self.folderFeedIDs = nil
        }
        self.readStatus = filters.readStatus
        self.starredOnly = filters.starredOnly == true
        self.downloadedOnly = filters.downloadedOnly == true
        self.dateRange = filters.dateRange
    }

    /// Test-only initializer.
    init(
        feedFilterID: UUID? = nil,
        folderFeedIDs: Set<UUID>? = nil,
        readStatus: SearchFilters.ReadStatus? = nil,
        starredOnly: Bool = false,
        downloadedOnly: Bool = false,
        dateRange: SearchFilters.DateRange? = nil
    ) {
        self.feedFilterID = feedFilterID
        self.folderFeedIDs = folderFeedIDs
        self.readStatus = readStatus
        self.starredOnly = starredOnly
        self.downloadedOnly = downloadedOnly
        self.dateRange = dateRange
    }
}

struct DetachedSearchResult: Sendable {
    let articleID: UUID
    let titleMatches: [NSRange]
    let summaryMatches: [NSRange]
}

// MARK: - Search Result

struct SearchResult: Identifiable {
    /// Stable across search runs — never regenerate per result construction.
    var id: UUID { article.id }
    let article: Article
    let feed: RSSFeed?
    let titleMatches: [NSRange]
    let summaryMatches: [NSRange]

    var hasMatches: Bool {
        !titleMatches.isEmpty || !summaryMatches.isEmpty
    }
}

// MARK: - Search Filters

struct SearchFilters {
    var feed: RSSFeed?
    var folder: Folder?
    var readStatus: ReadStatus?
    var starredOnly: Bool?
    var downloadedOnly: Bool?
    var dateRange: DateRange?

    init(feed: RSSFeed? = nil, folder: Folder? = nil, readStatus: ReadStatus? = nil, starredOnly: Bool? = nil, downloadedOnly: Bool? = nil, dateRange: DateRange? = nil) {
        self.feed = feed
        self.folder = folder
        self.readStatus = readStatus
        self.starredOnly = starredOnly
        self.downloadedOnly = downloadedOnly
        self.dateRange = dateRange
    }

    enum ReadStatus: Sendable {
        case all, read, unread
    }

    enum DateRange: Sendable {
        case all, today, thisWeek, thisMonth
    }

    var activeFilterCount: Int {
        var count = 0
        if feed != nil { count += 1 }
        if folder != nil { count += 1 }
        if let readStatus, readStatus != .all { count += 1 }
        if starredOnly == true { count += 1 }
        if downloadedOnly == true { count += 1 }
        if let dateRange, dateRange != .all { count += 1 }
        return count
    }

    var hasActiveFilters: Bool {
        activeFilterCount > 0
    }

    /// Deterministic identity string for staleness detection. Two
    /// `SearchFilters` with the same fingerprint produce the same
    /// search results given the same query — used by `SearchView`'s
    /// snapshot guard to suppress out-of-order results when the user
    /// changes filters mid-flight. We don't conform `SearchFilters`
    /// to `Equatable` because `RSSFeed` / `Folder` are SwiftData
    /// `@Model` classes; an ID-based fingerprint avoids forcing
    /// equality semantics on the persistence layer.
    var fingerprint: String {
        var parts: [String] = []
        parts.append(feed?.id.uuidString ?? "-")
        parts.append(folder?.id.uuidString ?? "-")
        parts.append(readStatus.map { String(describing: $0) } ?? "-")
        parts.append(starredOnly == true ? "1" : "0")
        parts.append(downloadedOnly == true ? "1" : "0")
        parts.append(dateRange.map { String(describing: $0) } ?? "-")
        return parts.joined(separator: "|")
    }
}
