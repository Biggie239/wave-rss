import Foundation

/// Protocol that the `SummarizeArticleIntent` uses to obtain a summary for an
/// article by ID. Keeping it separate from `ArticleSummaryService` means:
///
/// 1. The intent's logic can be unit-tested with a stub — no FoundationModels,
///    no SwiftData, no MainActor dependency required in tests.
/// 2. The production path (`CurrentContainerArticleSummarizer`) is a thin
///    adapter that resolves the live container and calls the existing service,
///    mirroring the call-site behaviour in `ReaderView+Actions.swift` exactly.
nonisolated protocol ArticleSummarizing: Sendable {
    /// Returns a TL;DR and key takeaways for the article with the given ID.
    /// Throws `SummarizeIntentError.articleNotFound` when no article with that
    /// ID exists in the store, or propagates any error from the summary service.
    func summary(forArticleID id: UUID) async throws -> ArticleSummaryResult
}

/// Value type returned by `ArticleSummarizing`. Sendable and Equatable so it
/// can cross actor boundaries and be compared in tests without boxing.
nonisolated struct ArticleSummaryResult: Sendable, Equatable {
    let tldr: String
    /// Persisted for cache parity and future `ReturnsValue` use;
    /// the spoken Siri dialog uses only `tldr`.
    let takeaways: [String]
}
