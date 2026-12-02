import Foundation
import SwiftData
import os

/// One-shot migration that collapses pre-existing duplicate `Article` rows.
///
/// Before the cross-feed dedup landed, `FeedManager.refreshFeed` only checked
/// for an existing `guid` within the same feed. ARD operates Tagesschau and
/// Sportschau as separate feeds that frequently republish the same item with
/// the same guid, so existing installs accumulated duplicate rows whose
/// `isRead` flags drifted apart. This manager runs once per install, merges
/// the state flags across duplicates, deletes the losers, and corrects the
/// surviving feed's `unreadCount`.
enum DuplicateArticleBackfillManager {

    struct Outcome: Equatable, Sendable {
        var groupsExamined: Int = 0
        var duplicatesRemoved: Int = 0
        /// `false` when the SwiftData fetch or save failed. The persisted
        /// "backfill done" flag in `runIfNeeded` is only set when this is
        /// `true`, so a transient SwiftData error doesn't permanently
        /// skip the migration on every future launch (Codex P2, PR #7).
        var didComplete: Bool = true

        // Explicit nonisolated init so the synthesised memberwise init
        // doesn't inherit the file-default MainActor isolation. Called
        // from `nonisolated` static funcs above (and indirectly from
        // `BackfillExecutor`), so it must stay off the MainActor.
        nonisolated init(groupsExamined: Int = 0, duplicatesRemoved: Int = 0, didComplete: Bool = true) {
            self.groupsExamined = groupsExamined
            self.duplicatesRemoved = duplicatesRemoved
            self.didComplete = didComplete
        }
    }

    /// Run the backfill if it hasn't been completed yet (or always, when
    /// `force == true`). Only marks the migration as done when `run()`
    /// reports `didComplete == true` — a SwiftData fetch or save failure
    /// leaves the flag unset so the next launch retries.
    @discardableResult
    nonisolated static func runIfNeeded(modelContext: ModelContext, force: Bool = false) -> Outcome {
        let defaults = UserDefaults.standard
        let alreadyDone = defaults.bool(forKey: Constants.UserDefaultsKeys.duplicateArticleBackfillDone)
        if alreadyDone && !force {
            return Outcome()
        }
        let outcome = run(modelContext: modelContext)
        if outcome.didComplete {
            defaults.set(true, forKey: Constants.UserDefaultsKeys.duplicateArticleBackfillDone)
        } else {
            Logger.feed.warning("Duplicate article backfill did not complete cleanly; will retry on next launch")
        }
        Logger.feed.info("Duplicate article backfill: examined \(outcome.groupsExamined) groups, removed \(outcome.duplicatesRemoved) rows")
        return outcome
    }

    /// Idempotent core. Returns the number of groups inspected and rows
    /// removed, plus a `didComplete` flag set to `false` if the SwiftData
    /// fetch or save failed (so the caller can decide whether to mark
    /// the one-shot flag). Safe to call from tests.
    @discardableResult
    nonisolated static func run(modelContext: ModelContext) -> Outcome {
        guard let articles = try? modelContext.fetch(FetchDescriptor<Article>()) else {
            return Outcome(didComplete: false)
        }

        var groups: [String: [Article]] = [:]
        groups.reserveCapacity(articles.count)
        for article in articles {
            let key = ArticleDedupKey.key(guid: article.guid, url: article.url, title: article.title)
            groups[key, default: []].append(article)
        }

        var outcome = Outcome()

        for (_, members) in groups where members.count > 1 {
            outcome.groupsExamined += 1
            let survivor = chooseSurvivor(from: members)
            // Capture the survivor's read state BEFORE merging so we can
            // detect a `false → true` flip and reconcile its feed's
            // `unreadCount`. Without this, picking an interacted-but-unread
            // survivor and merging a read duplicate's flag leaves the
            // survivor's feed counter one too high (Codex P1, PR #7).
            let survivorWasUnread = !survivor.isRead
            mergeFlags(into: survivor, from: members)

            if survivorWasUnread, survivor.isRead,
               let feedID = survivor.feedID {
                FeedLocalUnread.add(-1, for: feedID, in: modelContext)
            }

            for duplicate in members where duplicate !== survivor {
                if !duplicate.isRead, let feedID = duplicate.feedID {
                    FeedLocalUnread.add(-1, for: feedID, in: modelContext)
                }
                modelContext.delete(duplicate)
                outcome.duplicatesRemoved += 1
            }
        }

        if outcome.duplicatesRemoved > 0 {
            do {
                try modelContext.save()
            } catch {
                // The dedup mutations only matter once persisted; if save
                // failed leave `didComplete` false so `runIfNeeded` keeps
                // the one-shot flag unset and the migration retries.
                Logger.feed.error("Duplicate backfill save failed: \(error.localizedDescription, privacy: .public)")
                outcome.didComplete = false
            }
        }
        return outcome
    }

    // MARK: - Internals

    /// Prefer a row the user has interacted with so we don't accidentally
    /// drop a starred/saved article. Falls back to the oldest `createdAt` so
    /// the surviving row keeps its existing identity in any external state.
    nonisolated private static func chooseSurvivor(from members: [Article]) -> Article {
        if let interacted = members.first(where: { $0.isStarred || $0.isReadLater || $0.isDownloaded }) {
            return interacted
        }
        if let read = members.first(where: { $0.isRead }) {
            return read
        }
        return members.min(by: { $0.createdAt < $1.createdAt }) ?? members[0]
    }

    nonisolated private static func mergeFlags(into survivor: Article, from members: [Article]) {
        for member in members where member !== survivor {
            if member.isRead { survivor.isRead = true }
            if member.isStarred { survivor.isStarred = true }
            if member.isReadLater { survivor.isReadLater = true }
            if member.isDownloaded { survivor.isDownloaded = true }
            if survivor.imageURL == nil { survivor.imageURL = member.imageURL }
            if (survivor.summary?.isEmpty ?? true), let summary = member.summary, !summary.isEmpty {
                survivor.summary = summary
            }
            if survivor.cachedImagePath == nil { survivor.cachedImagePath = member.cachedImagePath }
            if survivor.fullContent == nil { survivor.fullContent = member.fullContent }
        }
    }
}
