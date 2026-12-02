import Foundation
import SwiftData

/// Per-feed unread counter. Lives in `WaveLocal` so CloudKit cannot
/// overwrite device-local read state. Keyed by `RSSFeed.id` the same
/// way `Article.feedID` is — not a relationship (cross-store).
@Model
final class FeedLocalState {
    /// Local-only uniqueness is the persisted invariant. Must not be
    /// copied onto CloudKit models. Collapse of extra rows in
    /// `FeedLocalUnread` is unsaved-context hygiene only.
    @Attribute(.unique) var feedID: UUID = UUID()
    var unreadCount: Int = 0

    init(feedID: UUID, unreadCount: Int = 0) {
        self.feedID = feedID
        self.unreadCount = unreadCount
    }
}
