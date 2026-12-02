import AppIntents

/// Opens an article in Wave. Spotlight runs this when someone taps a saved
/// article in the system search, so `ArticleEntity` needs exactly one
/// `OpenIntent`.
struct OpenArticleIntent: OpenIntent {

    static let title: LocalizedStringResource = "Artikel öffnen"
    static let description = IntentDescription("Öffnet den Artikel in Wave.")

    @Parameter(title: "Artikel")
    var target: ArticleEntity

    func perform() async throws -> some IntentResult {
        let id = target.id
        await MainActor.run { Self.route(articleID: id, center: .shared) }
        return .result()
    }

    @MainActor
    static func route(articleID: UUID, center: IntentRouteCenter) {
        center.pendingArticleRoute = ArticleRoute(articleID: articleID, translate: false)
    }
}
