import Foundation
import SwiftData

/// Pure aggregation logic for the Home tab's unread counter — extracted
/// from `HomeView.fetchTotalUnreadCount()` so the SwiftData side
/// (a tight `fetchCount` for orphan unread articles) is the only
/// component running against the live store. Everything else is a
/// straight sum over the denormalised local `FeedLocalState.unreadCount`,
/// which `UnreadCountService` keeps honest via per-mutation deltas and
/// `reconcileUnreadCount` after every refresh.
///
/// Replaces a full unread-`Article` materialisation (hundreds of ms on
/// a 4k-unread store) with an O(visibleFeedCount) sum + a single
/// `COUNT` query for the orphan bucket. Behaviour-preserving across the
/// four article-state cases — see `HomeUnreadCountAggregationTests`.
///
/// `nonisolated` because the helper is pure data work with no UI state
/// and no `ModelContext` touch. The `feeds` array is supplied by the
/// caller (the view's `@Query` result), so any actor-bridging concerns
/// stay on the call site, not in this helper.
enum HomeUnreadCountAggregator {

    /// Sum unread counts over feeds whose `showInHome` flag is true.
    /// Hidden feeds — and feeds with a zero counter — contribute
    /// nothing. The caller adds the orphan unread count from a
    /// SwiftData `fetchCount` (`feedID == nil`) to match the legacy
    /// "guard let feedID else { return true }" branch.
    nonisolated static func homeFeedSum(feeds: [RSSFeed], unreadCounts: [UUID: Int]) -> Int {
        feeds.reduce(0) { partial, feed in
            feed.showInHome ? partial + (unreadCounts[feed.id] ?? 0) : partial
        }
    }
}
