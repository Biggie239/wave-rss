import Foundation
import SwiftData

/// Decides whether Wave may ask for an App Store rating via the system
/// prompt. Pure rule set so the thresholds are testable without
/// StoreKit or a model context. Apple additionally caps the system
/// prompt at three displays per 365 days; these rules only decide when
/// Wave *asks*, never whether the sheet actually appears.
nonisolated enum ReviewPromptPolicy {
    static let minimumArticlesRead = 10
    static let minimumReadingDays = 3
    static let minimumDaysBetweenPrompts = 90

    struct History: Equatable {
        var lastPromptedVersion: String?
        var lastPromptDate: Date?
    }

    static func shouldRequest(
        articlesRead: Int,
        readingDays: Int,
        currentVersion: String,
        history: History,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard articlesRead >= minimumArticlesRead,
              readingDays >= minimumReadingDays,
              history.lastPromptedVersion != currentVersion else {
            return false
        }
        guard let lastPromptDate = history.lastPromptDate else { return true }
        guard let earliestNext = calendar.date(
            byAdding: .day,
            value: minimumDaysBetweenPrompts,
            to: lastPromptDate
        ) else {
            return false
        }
        return now >= earliestNext
    }
}

/// Remembers when Wave last asked for a rating. Local only, never synced.
struct ReviewPromptStore {
    private static let lastVersionKey = "reviewPrompt.lastPromptedVersion"
    private static let lastDateKey = "reviewPrompt.lastPromptDate"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var history: ReviewPromptPolicy.History {
        ReviewPromptPolicy.History(
            lastPromptedVersion: defaults.string(forKey: Self.lastVersionKey),
            lastPromptDate: defaults.object(forKey: Self.lastDateKey) as? Date
        )
    }

    func recordPrompt(version: String, at date: Date) {
        defaults.set(version, forKey: Self.lastVersionKey)
        defaults.set(date, forKey: Self.lastDateKey)
    }
}

/// Reads the reading history from the local `ReadingStats` rows (one per
/// day) and records the prompt when the policy allows it. The caller
/// shows the system prompt only when this returns `true`.
enum ReviewPromptCoordinator {
    /// App Store page that opens the "write a review" sheet directly.
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6758680022?action=write-review")!

    static func claimPromptIfEligible(
        modelContext: ModelContext,
        store: ReviewPromptStore = ReviewPromptStore(),
        currentVersion: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
        now: Date = Date()
    ) -> Bool {
        guard let currentVersion,
              let days = try? modelContext.fetch(FetchDescriptor<ReadingStats>()) else {
            return false
        }
        let articlesRead = days.reduce(0) { $0 + $1.articlesRead }
        let readingDays = days.filter { $0.articlesRead > 0 }.count
        guard ReviewPromptPolicy.shouldRequest(
            articlesRead: articlesRead,
            readingDays: readingDays,
            currentVersion: currentVersion,
            history: store.history,
            now: now
        ) else {
            return false
        }
        store.recordPrompt(version: currentVersion, at: now)
        return true
    }

    /// Runs after a reader closed. Waits for the pop or column switch to
    /// settle, then asks only if no reader is visible anywhere: a reader that
    /// reappeared (Duo fold, size change) or a different article opened in
    /// the meantime means the person is reading again. The prompt history is
    /// claimed only after that check, so a suppressed ask keeps its slot.
    static func promptAfterReaderClosed(
        settleDelay: Duration = .seconds(1),
        visibleArticleIDs: () -> Set<UUID>,
        claim: () -> Bool,
        request: () -> Void
    ) async {
        try? await Task.sleep(for: settleDelay)
        guard !Task.isCancelled,
              visibleArticleIDs().isEmpty,
              claim() else {
            return
        }
        request()
    }
}
