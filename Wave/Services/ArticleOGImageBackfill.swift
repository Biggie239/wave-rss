import Foundation

/// Shared selection rules for Open Graph image backfill when an RSS/Atom
/// item ships without media (e.g. ESPN's text-only feed).
///
/// Used by the **post-subscribe / refresh ingest** path in `FeedManager`.
/// Visible cards resolve through `ArticleOGImageResolver` instead — do not
/// wire lists back into `select`.
nonisolated enum ArticleOGImageBackfill: Sendable {

    struct Candidate: Sendable, Equatable {
        let id: UUID
        let articleURL: URL
    }

    /// Returns up to `limit` candidates that still need an OG attempt,
    /// preserving input order (newest-first from the ingest batch).
    static func select(
        from candidates: [Candidate],
        excluding attemptedIDs: Set<UUID>,
        limit: Int
    ) -> [Candidate] {
        guard limit > 0 else { return [] }
        var selected: [Candidate] = []
        selected.reserveCapacity(min(limit, candidates.count))
        for candidate in candidates {
            guard selected.count < limit else { break }
            guard !attemptedIDs.contains(candidate.id) else { continue }
            selected.append(candidate)
        }
        return selected
    }
}
