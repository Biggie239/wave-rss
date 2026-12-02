import Foundation

/// Per-Reader single-flight owner for expensive structured parses.
///
/// At most one parse body runs at a time **for this flight**. A newer
/// request waits for the prior job to finish, then either runs (if still
/// current) or returns `nil` (if invalidated / superseded). Own one
/// instance per `ReaderView` so multi-window Readers cannot cancel each
/// other. `ArticleExtractor` itself is not cooperatively cancellable
/// mid-parse — serialization still bounds CPU stacking within one Reader.
actor ReaderStructuredParseFlight {
    private var epoch = 0
    /// The most recently queued job. Every new job waits for it, so jobs
    /// form a chain in request order.
    private var lastJob: Task<[ContentBlock]?, Never>?

    /// Peak concurrent parser bodies observed (for tests / diagnostics).
    private(set) var peakConcurrentParses = 0
    /// Requests accepted so far (for tests: proves a `run` has queued up).
    private(set) var acceptedRequests = 0
    private var activeParses = 0

    /// Bumps the epoch so any waiter or in-flight publisher is discarded.
    /// Does not interrupt a non-cooperative extractor body already running;
    /// the next `run` still waits for that body so concurrency stays ≤ 1.
    func invalidate() {
        epoch += 1
    }

    /// Runs `parse` after any prior job finishes. Returns `nil` when this
    /// request was superseded while waiting or after the parse completed.
    ///
    /// The job is linked behind its predecessor before the first suspension.
    /// The earlier version waited on a shared handle and cleared it after
    /// its own parse; a waiter that resumed first had its handle wiped by
    /// the finished request, and the next request overlapped the waiter's
    /// parse (B-038).
    func run(
        html: String,
        parse: @escaping @Sendable (String) -> [ContentBlock]
    ) async -> [ContentBlock]? {
        epoch += 1
        acceptedRequests += 1
        let myEpoch = epoch

        let previous = lastJob
        let job = Task<[ContentBlock]?, Never> {
            _ = await previous?.value
            guard myEpoch == epoch else { return nil }

            activeParses += 1
            peakConcurrentParses = max(peakConcurrentParses, activeParses)
            let blocks = await Task.detached(priority: .userInitiated) {
                parse(html)
            }.value
            activeParses -= 1
            return blocks
        }
        lastJob = job

        let blocks = await job.value
        // Only the newest job may drop the chain; an older one finishing
        // late must not unlink a job that is still running.
        if lastJob == job { lastJob = nil }

        guard myEpoch == epoch else { return nil }
        return blocks
    }

    /// Test seam — reset counters between cases.
    func resetDiagnostics() {
        peakConcurrentParses = 0
        activeParses = 0
        acceptedRequests = 0
    }
}

/// Owns the deferred Reader structured-parse lifecycle: single-flight parse,
/// cancel/invalidate on dismiss, publish only when the Reader still shows
/// the same article and the outer task was not cancelled.
nonisolated enum ReaderDeferredStructuredParse {
    static func shouldPublish(
        expectedArticleID: UUID,
        currentArticleID: UUID,
        isCancelled: Bool
    ) -> Bool {
        !isCancelled && expectedArticleID == currentArticleID
    }

    /// Schedules a single-flight parse on the caller's Reader-owned `flight`.
    /// Caller must cancel any prior outer task, retain the returned task
    /// (e.g. in `@State`), and cancel + `invalidate` that same flight on
    /// Reader disappearance.
    @MainActor
    @discardableResult
    static func schedule(
        html: String,
        expectedArticleID: UUID,
        currentArticleID: @escaping @MainActor () -> UUID,
        flight: ReaderStructuredParseFlight,
        parse: @escaping @Sendable (String) -> [ContentBlock] = {
            ArticleExtractor().extractStructuredContent(from: $0)
        },
        publish: @escaping @MainActor ([ContentBlock]) -> Void
    ) -> Task<Void, Never> {
        Task {
            let blocks = await flight.run(html: html, parse: parse)
            guard let blocks else { return }

            guard shouldPublish(
                expectedArticleID: expectedArticleID,
                currentArticleID: currentArticleID(),
                isCancelled: Task.isCancelled
            ) else {
                return
            }

            publish(blocks)
        }
    }
}
