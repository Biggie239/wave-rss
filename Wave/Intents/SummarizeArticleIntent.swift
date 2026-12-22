import AppIntents

// MARK: - Error type

/// Errors surfaced to the system from `SummarizeArticleIntent`.
///
/// Conforming to `CustomLocalizedStringResourceConvertible` lets Siri and
/// Shortcuts speak or display the localised message automatically when the
/// intent throws.
enum SummarizeIntentError: Error, CustomLocalizedStringResourceConvertible {
    case articleNotFound
    /// The article exists but has no extractable content yet. Siri speaks
    /// the German message; the user can open the article once to prime it.
    case noContentYet
    /// Extraction or a network error prevented loading the article body, or
    /// a save after summarisation failed. Siri speaks the German message.
    case couldNotLoad

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .articleNotFound:
            return "Artikel nicht gefunden."
        case .noContentYet:
            return "Der Artikel wurde noch nicht geladen. Öffne ihn einmal in Wave, dann kann ich ihn zusammenfassen."
        case .couldNotLoad:
            return "Der Artikel konnte nicht geladen werden. Öffne ihn einmal in Wave, dann kann ich ihn zusammenfassen."
        }
    }
}

// MARK: - Intent

/// Summarises a single RSS article on-device and returns the TL;DR as a
/// spoken/displayed dialog.
///
/// **Design constraints (per Task-0 research):**
/// - No streaming intent API is exposed in iOS 27 — the result is returned as
///   a single `IntentDialog` after `perform()` completes.
/// - On-device is automatic: `ArticleSummaryService` uses `SystemLanguageModel`
///   only and never contacts Apple's servers.
///
/// **Testability:** all logic lives in the `nonisolated static run(…)` helper.
/// `perform()` is a thin shell that resolves the `@Dependency` and delegates —
/// following the same pattern as `ArticleEntityQuery`.
///
/// **Isolation note:** the struct is NOT marked `nonisolated` at type level
/// because the mutable `@Dependency var summarizer` stored property cannot
/// carry that attribute in Swift 6 strict-concurrency mode. Individual methods
/// are marked as needed.
struct SummarizeArticleIntent: AppIntent {

    static let title: LocalizedStringResource = "Artikel zusammenfassen"
    static let description = IntentDescription(
        "Fasst einen Artikel aus Wave auf dem Gerät in wenigen Sätzen zusammen und gibt die Zusammenfassung als Antwort aus. Wave speichert sie beim Artikel; der Lesestatus ändert sich nicht.",
        searchKeywords: ["Zusammenfassung", "Kurzfassung", "worum geht es"]
    )

    @Parameter(title: "Artikel", description: "Der Wave-Artikel, der zusammengefasst wird.")
    var article: ArticleEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$article) zusammenfassen")
    }

    @Dependency
    var summarizer: CurrentContainerArticleSummarizer

    // MARK: - perform

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = try await Self.run(articleID: article.id, summarizer: summarizer)
        return .result(dialog: IntentDialog("\(result.tldr)"))
    }

    // MARK: - Testable static helper

    /// All logic lives here so tests can inject any `ArticleSummarizing`
    /// stub without touching `AppDependencyManager`.
    nonisolated static func run(
        articleID: UUID,
        summarizer: any ArticleSummarizing
    ) async throws -> ArticleSummaryResult {
        try await summarizer.summary(forArticleID: articleID)
    }
}
