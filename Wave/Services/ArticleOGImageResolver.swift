import Foundation
import SwiftData
import Observation

/// Serializes Open Graph image resolution for visible article cards.
///
/// Why this exists: feeds like ESPN ship no media in RSS. Resolving
/// `og:image` means downloading each article's HTML — cheap enough one
/// at a time, expensive if every scrolling row fires in parallel.
///
/// Policy:
/// - Cards enqueue when they appear without `imageURL`.
/// - At most `maxConcurrent` HTML fetches run at once (list stays scrollable).
/// - Each article ID is attempted once per generation (success or fail).
/// - `resetAttempts()` clears claims **and** pending jobs, then bumps
///   `generation` so still-visible cards re-arm via `.task(id:)`.
/// - Persistence is by article ID on the shared `ModelContext` — cards
///   do not capture apply closures.
@MainActor
@Observable
final class ArticleOGImageResolver {

    static let shared = ArticleOGImageResolver()

    /// Visible-path concurrency — lower than post-ingest
    /// (`Constants.Concurrency.maxOGImageFetch`) so scroll stays light.
    var maxConcurrent: Int = Constants.Concurrency.maxVisibleOGImageFetch

    /// Bumped on `resetAttempts()` so card `.task(id:)` re-runs for
    /// still-on-screen image-less rows after pull-to-refresh.
    private(set) var generation: Int = 0

    /// Soft cap on waiting jobs — fast fling through a media-less feed
    /// should not retain unbounded `ModelContext` work items.
    var maxPending: Int = 40

    private struct Job {
        let id: UUID
        let pageURL: URL
        let modelContext: ModelContext
        let generation: Int
    }

    private var pending: [Job] = []
    private var attemptedIDs: Set<UUID> = []
    private var runningIDs: Set<UUID> = []
    private var runningCount = 0

    // Workaround for Swift 6.x + iOS 26 runtime bug where implicit
    // isolated deinit on `@MainActor` classes can crash in
    // `swift_task_deinitOnExecutorImpl` (swiftlang/swift#87316).
    nonisolated deinit { }

    /// Enqueue a visible image-less article. Returns immediately after
    /// scheduling; the caller must not await the network round-trip.
    func enqueue(
        articleID: UUID,
        pageURL: URL,
        modelContext: ModelContext
    ) {
        guard !attemptedIDs.contains(articleID),
              !runningIDs.contains(articleID),
              !pending.contains(where: { $0.id == articleID }) else {
            return
        }
        if pending.count >= maxPending {
            pending.removeFirst()
        }
        pending.append(
            Job(
                id: articleID,
                pageURL: pageURL,
                modelContext: modelContext,
                generation: generation
            )
        )
        pump()
    }

    /// Clears attempts and pending work, then bumps `generation` so
    /// visible cards re-enqueue after pull-to-refresh.
    func resetAttempts() {
        attemptedIDs.removeAll()
        pending.removeAll()
        generation &+= 1
    }

    /// Test seam — pending + running + attempted counts.
    var debugCounts: (pending: Int, running: Int, attempted: Int, generation: Int) {
        (pending.count, runningCount, attemptedIDs.count, generation)
    }

    /// Test seam — drain without network.
    func resetForTesting() {
        pending.removeAll()
        attemptedIDs.removeAll()
        runningIDs.removeAll()
        runningCount = 0
        generation = 0
        maxConcurrent = Constants.Concurrency.maxVisibleOGImageFetch
        maxPending = 40
    }

    private func pump() {
        while runningCount < maxConcurrent, !pending.isEmpty {
            let job = pending.removeFirst()
            runningCount += 1
            runningIDs.insert(job.id)
            let pageURL = job.pageURL
            let articleID = job.id
            let context = job.modelContext
            let jobGeneration = job.generation
            Task { @MainActor in
                let imageURL = await OGImageFetcher.fetchOGImage(from: pageURL)
                if let imageURL {
                    Self.apply(imageURL: imageURL, articleID: articleID, modelContext: context)
                }
                self.runningIDs.remove(articleID)
                self.runningCount -= 1
                if jobGeneration == self.generation {
                    self.attemptedIDs.insert(articleID)
                } else if Self.stillNeedsImage(articleID: articleID, modelContext: context) {
                    // Refresh bumped generation while this fetch was in
                    // flight — re-queue under the new generation so a
                    // still-visible failed card is not stuck until it
                    // leaves the viewport.
                    self.enqueue(
                        articleID: articleID,
                        pageURL: pageURL,
                        modelContext: context
                    )
                }
                self.pump()
            }
        }
    }

    /// Canonical write path — look up by stable article UUID.
    static func apply(imageURL: URL, articleID: UUID, modelContext: ModelContext) {
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.id == articleID }
        )
        descriptor.fetchLimit = 1
        guard let article = try? modelContext.fetch(descriptor).first else { return }
        guard article.imageURL == nil else { return }
        article.imageURL = imageURL
        modelContext.save(.background, "og image")
    }

    static func stillNeedsImage(articleID: UUID, modelContext: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.id == articleID }
        )
        descriptor.fetchLimit = 1
        guard let article = try? modelContext.fetch(descriptor).first else { return false }
        return article.imageURL == nil
    }
}
