import AppIntents

// MARK: - Intent

/// Returns up to `limit` unread articles as a `[ArticleEntity]` value that
/// Shortcuts/Siri can chain into follow-up actions ("summarise the first one").
///
/// **Multi-turn entry point:** `ReturnsValue<[ArticleEntity]>` lets Siri resolve
/// subsequent actions (e.g. "SummarizeArticleIntent") against the returned
/// collection without an extra lookup round-trip. This was verified during
/// Task-0 iOS-27 SDK research — no additional API is required.
///
/// **Isolation note:** the struct is NOT `nonisolated` at type level because the
/// mutable `@Dependency var store` stored property cannot carry that attribute in
/// Swift-6 strict-concurrency mode. Logic lives in `nonisolated static` helpers.
struct ShowUnreadIntent: AppIntent {

    static let title: LocalizedStringResource = "Ungelesene Artikel zeigen"
    static let description = IntentDescription("Zeigt deine ungelesenen Artikel.")

    /// Number of articles to return. Clamped to 1…50 inside `unreadEntities`;
    /// Shortcuts UI can pass arbitrary values (negative, zero, huge integers)
    /// from user-edited parameter fields, so we must never trust this raw.
    @Parameter(title: "Anzahl", default: 5)
    var limit: Int

    @Dependency
    var store: CurrentContainerArticleStore

    // MARK: - perform

    func perform() async throws -> some IntentResult & ReturnsValue<[ArticleEntity]> & ProvidesDialog {
        let items = try await Self.unreadEntities(limit: limit, store: store)
        return .result(value: items, dialog: Self.dialog(for: items))
    }

    // MARK: - Testable static helpers

    /// Fetches unread articles from `store`, clamping `limit` to the valid
    /// range 1…50 before calling the store.
    ///
    /// **Clamp rationale:** Shortcuts/Siri can supply any integer — negative or
    /// zero values would produce an empty or meaningless response, and very
    /// large values (e.g. Int.max) could strain the store and the Siri response
    /// UI. The caller's intent is always "show some unread articles", so
    /// clamping silently to 1…50 is more helpful than rejecting out-of-range
    /// input with an error.
    nonisolated static func unreadEntities(
        limit: Int,
        store: any ArticleStore
    ) async throws -> [ArticleEntity] {
        let clamped = max(1, min(50, limit))
        return try await store.unreadArticles(limit: clamped).map(ArticleEntity.init)
    }

    /// Builds a pluralization-aware dialog for the returned article list.
    ///
    /// - 0 articles → "Du hast keine ungelesenen Artikel."
    /// - 1 article  → "Du hast einen ungelesenen Artikel: „<title>“."
    /// - n articles → "Du hast <n> ungelesene Artikel. Der neueste ist „<title>“."
    ///
    /// The newest title is always the first element because `unreadArticles`
    /// sorts descending by `publishedAt`.
    nonisolated static func dialog(for items: [ArticleEntity]) -> IntentDialog {
        IntentDialog("\(dialogText(for: items))")
    }

    /// Returns the localized dialog string — extracted so tests can assert
    /// wording without importing AppIntents or probing the opaque `IntentDialog`.
    ///
    /// **Why a manual 0/1/n switch instead of a plural-variation catalog entry:**
    /// the zero case is a different sentence, not a plural form of the others,
    /// and the singular case adds a colon the plural case does not have. All four
    /// shipped languages (de/en/es/fr) share the one/other plural split, so the
    /// switch is exact for them. A proper `.stringsdict`-style variation stays on
    /// the follow-up list for languages with richer plural rules.
    nonisolated static func dialogText(for items: [ArticleEntity]) -> String {
        switch items.count {
        case 0:
            return String(localized: "Du hast keine ungelesenen Artikel.")
        case 1:
            return String(localized: "Du hast einen ungelesenen Artikel: \(items[0].title.localizedQuoted()).")
        default:
            return String(localized: "Du hast \(items.count) ungelesene Artikel. Der neueste ist \(items[0].title.localizedQuoted()).")
        }
    }
}
