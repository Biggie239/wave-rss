import Foundation
import os
import os.signpost

/// Pure pagination loop that walks raw fetched chunks until enough
/// *visible* items have been collected. Used by Home (`HomeView.
/// fetchArticles`) where the SwiftData query covers all articles but
/// only a subset is meant to render in the Home tab (`feed.showInHome
/// == true`).
///
/// The bug guarded against here: incrementing the raw cursor by the
/// full chunk size — even when the inner loop already collected
/// `pageSize` visible articles after consuming only the first half of
/// the chunk — silently dropped the remaining visible articles in the
/// chunk on the next page load. The loop now advances the cursor only
/// by the number of raw rows actually inspected.
nonisolated enum HomePagination {

    /// - Parameters:
    ///   - pageSize: how many *visible* items the caller wants
    ///   - fetchChunk: closure that fetches the next raw chunk; the
    ///     argument is the offset *within this call* (i.e. how many
    ///     raw rows were already consumed by previous iterations).
    ///     Caller is responsible for adding the global starting offset
    ///   - isVisible: predicate that classifies a raw item as visible
    ///     for the Home surface
    /// - Returns:
    ///   - `articles`: visible items, capped at `pageSize`
    ///   - `rawConsumed`: how many raw rows were inspected — caller
    ///     adds this to its global cursor so the next page picks up
    ///     immediately after the last inspected raw row
    static func collectVisible<A>(
        pageSize: Int,
        fetchChunk: (Int) -> [A],
        isVisible: (A) -> Bool
    ) -> (articles: [A], rawConsumed: Int) {
        let signpostID = PerformanceSignpost.signposter.makeSignpostID()
        let state = PerformanceSignpost.signposter.beginInterval("HomeFeedByIDPage", id: signpostID)
        defer { PerformanceSignpost.signposter.endInterval("HomeFeedByIDPage", state) }

        guard pageSize > 0 else { return ([], 0) }

        var collected: [A] = []
        collected.reserveCapacity(pageSize)
        var consumed = 0

        outer: while collected.count < pageSize {
            let raw = fetchChunk(consumed)
            if raw.isEmpty { break }
            for item in raw {
                consumed += 1
                guard isVisible(item) else { continue }
                collected.append(item)
                if collected.count == pageSize { break outer }
            }
        }

        return (collected, consumed)
    }
}
