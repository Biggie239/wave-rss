import AppIntents
import OSLog

// MARK: - Intent

/// Opens Wave and navigates to the article, then triggers the system
/// translation sheet inside `ReaderView`.
///
/// **Why the foreground?**
/// Apple's `TranslationSession` / `.translationPresentation` modifier is
/// UI-bound — it can only be activated from within a live SwiftUI view.
/// There is no headless translation API. The intent therefore delegates
/// all translation work to the app: it writes a route to
/// `IntentRouteCenter.shared` and lets the UI react after foregrounding.
///
/// **Ordering semantics (corrected):** in the foreground mode the system
/// foregrounds the app *before* `perform()` is called, not after.
/// This means on a cold launch the app's view hierarchy may not yet have
/// installed its `.onChange` observers by the time `perform()` writes the
/// route. To cover that race, both `ContentView` and `iPadContentView`
/// use `.onChange(of:initial:true)` (iOS 17+) so the handler fires once
/// on install regardless of whether a route already sits in the center.
///
/// `supportedModes` only exists from iOS 26, and iOS 18.6 still reads
/// `openAppWhenRun`, so both stay until the deployment target reaches 26.
/// Every other intent runs in the background, the default on both systems.
///
/// **Isolation note:** `perform()` is called on a non-isolated async
/// context by App Intents. We hop to `MainActor` explicitly before
/// writing the route because `IntentRouteCenter` is `@MainActor`.
/// The `@Dependency`-bearing struct itself is NOT marked `nonisolated`
/// at type level for the same reason as `SummarizeArticleIntent`.
struct TranslateArticleIntent: AppIntent {

    static let title: LocalizedStringResource = "Artikel übersetzen"
    static let description = IntentDescription(
        "Öffnet einen Artikel in Wave und ruft dort die Übersetzungsansicht des Systems auf. Die App kommt dafür in den Vordergrund. Den übersetzten Text gibt diese Aktion nicht zurück.",
        searchKeywords: ["Übersetzung", "in meine Sprache"]
    )
    static let openAppWhenRun: Bool = true

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Artikel", description: "Der Wave-Artikel, der in der Übersetzungsansicht geöffnet wird.")
    var article: ArticleEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$article) übersetzen")
    }

    // MARK: - perform

    /// App Intents calls `perform()` from a non-isolated async context.
    /// We hop to `MainActor` explicitly to write the `@MainActor`-isolated
    /// `IntentRouteCenter`. The system foregrounds the app before `perform()`
    /// is called; `ContentView`/`iPadContentView` use `.onChange(initial:true)`
    /// to consume any route that was written before their observers installed.
    func perform() async throws -> some IntentResult {
        let id = article.id
        await MainActor.run { Self.route(articleID: id, center: .shared) }
        return .result()
    }

    // MARK: - Testable static helper

    /// Writes the translation route to `center`. Separated from `perform()`
    /// so tests can inject an isolated `IntentRouteCenter` instance without
    /// touching the process-wide singleton.
    ///
    /// Must be called on the `MainActor` — `IntentRouteCenter` is `@MainActor`.
    @MainActor
    static func route(articleID: UUID, center: IntentRouteCenter) {
        center.pendingArticleRoute = ArticleRoute(articleID: articleID, translate: true)
        Logger.intents.info("TranslateArticleIntent: route set for article \(articleID, privacy: .public)")
    }

    // MARK: - Consume helper

    /// Attempts to consume a pending translation route for `articleID`.
    ///
    /// Returns `true` and clears the route if `center.pendingArticleRoute`
    /// matches `articleID` with `translate == true`.
    /// Returns `false` without mutation if there is no matching route.
    ///
    /// Must be called on the `MainActor` (called from SwiftUI `.onAppear`
    /// and `.onChange`, both of which run on the main actor).
    @MainActor
    static func consumeRoute(for articleID: UUID, center: IntentRouteCenter) -> Bool {
        guard let route = center.pendingArticleRoute,
              route.articleID == articleID,
              route.translate else {
            return false
        }
        center.pendingArticleRoute = nil
        Logger.intents.info("TranslateArticleIntent: route consumed for article \(articleID, privacy: .public)")
        return true
    }
}
