import SwiftUI
import SwiftData

/// Reading-progress save/load + scroll-restore lifted out of
/// `ReaderView` per the audit's "ReaderView weiter zerlegen"
/// recommendation. Owns the `ReadingProgress` SwiftData model's
/// lifecycle from the Reader's perspective:
/// - Load any saved progress for the current article on appear
/// - Scroll back to the saved position as content arrives, until the
///   person scrolls (`ReaderRestorePlan`)
/// - Persist progress when the user scrolls past the 5% threshold
///
/// Same-module extension: `@State` + `@Environment(\.modelContext)`
/// of the parent `ReaderView` are reachable here.
extension ReaderView {

    // MARK: - Load

    /// Fetch the persisted `ReadingProgress` row matching this
    /// article's id, if any, and arm the restore plan with it.
    func loadReadingProgress() {
        let articleID = article.id
        let descriptor = FetchDescriptor<ReadingProgress>(
            predicate: #Predicate { $0.articleID == articleID }
        )

        if let progress = try? modelContext.fetch(descriptor).first {
            savedProgress = progress
            restorePlan.load(savedProgress: progress.scrollPosition)
            restoreSavedScrollPositionIfNeeded()
        }
    }

    // MARK: - Restore

    /// Moves to the saved position whenever the layout changes, until the
    /// person scrolls themselves (`ReaderRestorePlan`). Summary, extracted
    /// full text and structured blocks arrive one after another; following
    /// each step keeps the saved share instead of landing on the first,
    /// shorter layout.
    func restoreSavedScrollPositionIfNeeded() {
        guard let targetY = restorePlan.target(for: scrollState.metrics) else { return }
        scrollPosition.scrollTo(y: targetY)
    }

    // MARK: - Save

    /// Persist the user's current scroll position to SwiftData.
    /// No-op for very early scrolls (≤5%) — the saved-position
    /// restore path treats those as "user hasn't really started
    /// reading yet" and skipping the write here matches that.
    func saveReadingProgress() {
        guard readingProgress > ReaderRestorePlan.minimumProgress else { return }

        if let existing = savedProgress {
            existing.updateProgress(readingProgress)
        } else {
            let newProgress = ReadingProgress(articleID: article.id, scrollPosition: readingProgress)
            modelContext.insert(newProgress)
            savedProgress = newProgress
        }

        modelContext.save(.background, "reading progress")
    }
}
