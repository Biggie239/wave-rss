import AppIntents

/// Saves an article to the "read later" list.
///
/// Maps to `ArticleStore.setReadLater(true, id:)` — the same flag the main app
/// uses for the bookmark/save feature.
///
/// **Isolation note:** the struct is NOT `nonisolated` at type level because the
/// mutable `@Dependency var store` stored property cannot carry that attribute
/// in Swift-6 strict-concurrency mode. Logic lives in `nonisolated static` helpers.
struct SaveArticleIntent: AppIntent {

    static let title: LocalizedStringResource = "Artikel speichern"
    static let description = IntentDescription(
        "Legt einen Artikel aus Wave auf die Liste „Später lesen“. Der Lesestatus des Artikels ändert sich dabei nicht.",
        searchKeywords: ["später lesen", "merken", "Leseliste"]
    )

    @Parameter(title: "Artikel", description: "Der Wave-Artikel, der für später gespeichert wird.")
    var article: ArticleEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$article) für später speichern")
    }

    @Dependency
    var store: CurrentContainerArticleStore

    // MARK: - perform

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await Self.run(articleID: article.id, title: article.title, store: store)
        return .result(dialog: IntentDialog("\(text)"))
    }

    // MARK: - Testable static helper

    /// Marks the article as read-later and returns the localized confirmation string.
    /// Throws `IntentsError.articleNotFound` (localized) if the id is unknown.
    nonisolated static func run(
        articleID: UUID,
        title: String,
        store: any ArticleStore
    ) async throws -> String {
        do {
            try await store.setReadLater(true, id: articleID)
        } catch ArticleStoreError.articleNotFound {
            throw IntentsError.articleNotFound
        } catch {
            throw IntentsError.actionFailed
        }
        return String(localized: "\(title.localizedQuoted()) für später gespeichert.")
    }
}
