import Foundation
import SwiftData

/// Reading-stats + reading-profile orchestration extracted from
/// `FeedManager` — Phase 6 (final) of the audit's modularisation
/// roadmap. Owns the daily-stats upsert and the cumulative
/// reading-profile category accumulation that fire after a single-
/// article `markAsRead`.
///
/// FeedManager calls into this from its
/// `UnreadCountService.Delegate.didMarkArticleAsReadIndividually(_:)`
/// conformance — so per-article reading-stats / reading-profile
/// updates only fire on the **single-article** read path, not on
/// batch / mark-all paths. That's a behaviour-preservation contract
/// pinned by the existing UnreadCountServiceTests; if we ever want
/// batches to also drive stats, the fix lives in the delegate impl,
/// not here.
@MainActor
final class ReadingStatsService {

    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional.
    nonisolated deinit { }

    // MARK: - Daily reading stats

    /// Upserts today's `ReadingStats` row and increments the article
    /// + reading-minutes counters. Best-effort persist — `try?` so a
    /// stats save failure can't poison the markAsRead UX path.
    func recordReadingStats(for article: Article) {
        let today = Calendar.current.startOfDay(for: Date())
        let descriptor = FetchDescriptor<ReadingStats>(
            predicate: #Predicate { $0.date == today }
        )

        let stats: ReadingStats
        if let existing = try? modelContext.fetch(descriptor).first {
            stats = existing
        } else {
            stats = ReadingStats(date: today)
            modelContext.insert(stats)
        }

        stats.recordArticle(
            readingMinutes: article.estimatedReadingMinutes ?? 1,
            category: nil
        )
        modelContext.save(.background, "reading stats")
    }

    // MARK: - Reading profile

    /// Upserts the singleton `ReadingProfile` row and accumulates the
    /// category weight for whatever category the article's feed
    /// resolves to. Categories come from `Self.detectCategory(feedTitle:)`.
    /// Best-effort persist for the same reason as `recordReadingStats`.
    func updateReadingProfile(for article: Article) {
        let descriptor = FetchDescriptor<ReadingProfile>()
        let profile: ReadingProfile
        if let existing = try? modelContext.fetch(descriptor).first {
            profile = existing
        } else {
            profile = ReadingProfile()
            modelContext.insert(profile)
        }

        if let feedID = article.feedID {
            let feedDescriptor = FetchDescriptor<RSSFeed>(
                predicate: #Predicate { $0.id == feedID }
            )
            if let feed = try? modelContext.fetch(feedDescriptor).first {
                let category = Self.category(for: feed)
                profile.recordReading(category: category)
            }
        }

        modelContext.save(.background, "reading stats")
    }

    // MARK: - Category

    /// Feeds from the recommended catalogs carry their category; only feeds
    /// the reader found elsewhere are guessed from the title (B-037).
    static func category(for feed: RSSFeed) -> String {
        category(feedURL: feed.url, feedTitle: feed.title)
    }

    static func category(feedURL: URL, feedTitle: String) -> String {
        FeedRecommendationService.catalogCategory(forFeedURL: feedURL)
            ?? detectCategory(feedTitle: feedTitle)
    }

    // MARK: - Category heuristic (testable)

    /// Maps a feed title to one of six built-in category labels via
    /// keyword matching. Pure heuristic — `nonisolated static` so
    /// it's testable from any actor without a model context.
    ///
    /// Keyword lists are intentionally a mix of English and German
    /// because the catalog spans both audiences. Falls back to
    /// `"Sonstiges"` when no list matches.
    nonisolated static func detectCategory(feedTitle: String) -> String {
        let title = feedTitle.lowercased()
        let categoryKeywords: [(category: String, keywords: [String])] = [
            ("Technologie", ["tech", "verge", "wired", "ars", "engadget", "techcrunch", "9to5", "macrumors", "code", "dev", "programming", "software", "apple", "google", "microsoft"]),
            ("Nachrichten", ["news", "zeit", "spiegel", "bbc", "reuters", "guardian", "nyt", "post", "politik", "nachrichten"]),
            ("Design",      ["design", "ux", "ui", "figma", "dribbble", "creative", "art", "gestaltung"]),
            ("Wissenschaft", ["science", "nature", "wissenschaft", "research", "physik", "nasa", "space"]),
            ("Sport",       ["sport", "espn", "athletic", "fußball", "football", "basketball", "nba", "nfl"]),
            ("Unterhaltung", ["entertainment", "film", "movie", "music", "gaming", "game", "kultur"])
        ]

        for (category, keywords) in categoryKeywords {
            if keywords.contains(where: { title.contains($0) }) {
                return category
            }
        }
        return "Sonstiges"
    }
}
