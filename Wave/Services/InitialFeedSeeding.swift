import Foundation
import Observation

/// Tracks the background feed seeding that follows onboarding. Home reads it
/// to show a loading state instead of "all caught up" until articles arrive.
@MainActor
@Observable
final class InitialFeedSeeding {
    static let shared = InitialFeedSeeding()

    private(set) var isRunning = false

    func begin() { isRunning = true }
    func end() { isRunning = false }

    /// Adds the seeded feeds with bounded parallelism, then ends the seeding.
    /// One feed after the other left Home on the first source for over a
    /// minute; unbounded would open dozens of connections at once.
    func run(
        urls: [URL],
        maxConcurrent: Int = Constants.Concurrency.maxInitialFeedSeeding,
        add: @escaping @MainActor (URL) async -> Void
    ) async {
        await withTaskGroup(of: Void.self) { group in
            var running = 0
            for url in urls {
                if running >= max(1, maxConcurrent) {
                    await group.next()
                    running -= 1
                }
                group.addTask { await add(url) }
                running += 1
            }
        }
        end()
    }

    nonisolated deinit { }
}

/// Home materializes its article list manually, so background arrivals do not
/// show up on their own. These rules decide when Home may reload without
/// pulling content out from under the reader.
enum HomeBackgroundArrivalReload {
    /// First unread articles arrived while the list is still empty.
    nonisolated static func shouldReloadEmptyList(
        listIsEmpty: Bool,
        isLoadingMore: Bool,
        previousUnread: Int,
        currentUnread: Int
    ) -> Bool {
        listIsEmpty && !isLoadingMore && currentUnread > previousUnread
    }

    /// Initial seeding finished: reload once so every seeded feed is in the
    /// list, unless the reader already loaded a further page. The raw fetch
    /// cursor is no proxy for that: it also counts hidden rows.
    nonisolated static func shouldReloadAfterSeeding(
        wasSeeding: Bool,
        isSeeding: Bool,
        hasLoadedAdditionalPage: Bool
    ) -> Bool {
        wasSeeding && !isSeeding && !hasLoadedAdditionalPage
    }
}
