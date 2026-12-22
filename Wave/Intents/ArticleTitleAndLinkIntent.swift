import AppIntents

/// Returns title and link of one or more articles as plain text.
///
/// Shortcuts hands an `ArticleEntity` to "Create Note" as a file, first with
/// the link and then also with the text representation in front (device checks
/// 2026-12-21 and 2026-12-22). A `String` result has the Shortcuts type "Text",
/// so it is meant to go into the body of a note or message.
///
/// The text comes from `ArticleEntity.shareText`, which checks the link before
/// it leaves the app (B-107).
struct ArticleTitleAndLinkIntent: AppIntent {

    static let title: LocalizedStringResource = "Titel und Link abrufen"
    static let description = IntentDescription(
        "Gibt Titel und Link von Artikeln aus Wave als Text zurück, zum Beispiel für eine Notiz oder eine Nachricht.",
        searchKeywords: ["teilen", "weitergeben", "Notiz"]
    )

    @Parameter(
        title: "Artikel",
        description: "Die Wave-Artikel, deren Titel und Link als Text zurückkommen.",
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var articles: [ArticleEntity]

    static var parameterSummary: some ParameterSummary {
        Summary("Titel und Link von \(\.$articles) abrufen")
    }

    // MARK: - perform

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: Self.text(for: articles))
    }

    // MARK: - Testable static helper

    /// Title and link per article, articles separated by a blank line.
    nonisolated static func text(for articles: [ArticleEntity]) -> String {
        articles.map(\.shareText).joined(separator: "\n\n")
    }
}
