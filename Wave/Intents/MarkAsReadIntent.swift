import AppIntents

// MARK: - Intent

/// Marks a single article as read.
///
/// Counter consistency (`FeedLocalState.unreadCount`) is fully handled inside
/// `SwiftDataArticleStore.setRead(_:id:)` — which mirrors the existing
/// `UnreadCountService` write path. No counter logic lives here.
///
/// **Isolation note:** the struct is NOT `nonisolated` at type level because the
/// mutable `@Dependency var store` stored property cannot carry that attribute
/// in Swift-6 strict-concurrency mode. Logic lives in `nonisolated static` helpers.
struct MarkAsReadIntent: AppIntent {

    static let title: LocalizedStringResource = "Artikel als gelesen markieren"
    static let description = IntentDescription(
        "Markiert einen Artikel in Wave als gelesen. Er zählt danach nicht mehr zu den ungelesenen Artikeln. War er ungelesen, entfernt Wave ihn dabei auch von der Liste „Später lesen“.",
        searchKeywords: ["erledigt", "abhaken"]
    )

    @Parameter(title: "Artikel", description: "Der Wave-Artikel, der als gelesen markiert wird.")
    var article: ArticleEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$article) als gelesen markieren")
    }

    @Dependency
    var store: CurrentContainerArticleStore

    // MARK: - perform

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await Self.run(articleID: article.id, title: article.title, store: store)
        return .result(dialog: IntentDialog("\(text)"))
    }

    // MARK: - Testable static helper

    /// Marks the article as read and returns the localized confirmation string.
    /// Throws `IntentsError.articleNotFound` (localized) if the id is unknown.
    nonisolated static func run(
        articleID: UUID,
        title: String,
        store: any ArticleStore
    ) async throws -> String {
        do {
            try await store.setRead(true, id: articleID)
        } catch ArticleStoreError.articleNotFound {
            throw IntentsError.articleNotFound
        } catch {
            throw IntentsError.actionFailed
        }
        return String(localized: "\(title.localizedQuoted()) als gelesen markiert.")
    }
}
