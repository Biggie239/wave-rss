import AppIntents

/// Adds an RSS feed subscription by URL.
///
/// **Limitation (accepted for this iteration):** `addFeed(url:)` inserts a
/// minimal `RSSFeed` with a host-derived title and no feed validation or
/// content refresh. Articles will appear after the next scheduled refresh.
/// If the URL does not point to a valid feed it stays an empty subscription —
/// the user can delete it manually. This is a known trade-off; a proper
/// feed-validation path is tracked separately in the backlog.
///
/// **URL validation + normalisation:** `FeedURLValidator.normalize` runs before
/// the store call — it rejects non-http(s) schemes (file://, ftp://, …) and
/// ensures a host is present. http:// and feed:// are upgraded to https://.
/// The store's `addFeed(url:)` additionally deduplicates against existing
/// subscriptions; its own https-upgrade is a no-op after normalisation.
///
/// **Isolation note:** the struct is NOT `nonisolated` at type level because the
/// mutable `@Dependency var store` stored property cannot carry that attribute
/// in Swift-6 strict-concurrency mode. Logic lives in `nonisolated static` helpers.
struct AddFeedIntent: AppIntent {

    static let title: LocalizedStringResource = "Feed hinzufügen"
    static let description = IntentDescription(
        "Abonniert in Wave einen RSS- oder Atom-Feed über seine Internetadresse. Ist er schon abonniert, bleibt es bei einem Abo. Ob die Adresse ein gültiger Feed ist, zeigt sich erst beim nächsten Aktualisieren; dann erscheinen auch seine Artikel.",
        searchKeywords: ["abonnieren", "Quelle hinzufügen", "RSS"]
    )

    @Parameter(title: "Feed-URL", description: "Die Internetadresse des Feeds, beginnend mit https://.")
    var url: URL

    static var parameterSummary: some ParameterSummary {
        Summary("Feed \(\.$url) hinzufügen")
    }

    @Dependency
    var store: CurrentContainerArticleStore

    // MARK: - perform

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await Self.run(url: url, store: store)
        return .result(dialog: IntentDialog("\(text)"))
    }

    // MARK: - Testable static helper

    /// Adds the feed and returns the localized confirmation string containing
    /// the feed title.
    ///
    /// Throws:
    /// - `IntentsError.invalidFeedURL` if the URL fails scheme/host validation
    ///   (file://, ftp://, missing host, etc.) — the user must supply a correct URL.
    /// - `IntentsError.feedCouldNotBeAdded` on any store-level persistence error.
    ///
    /// **normalize-vs-upgradedToHTTPS interaction:** `FeedURLValidator.normalize`
    /// upgrades http→https and rejects non-http(s) schemes before the URL reaches
    /// the store. `SwiftDataArticleStore.addFeed` also does http→https upgrades
    /// internally. The double-upgrade is idempotent (https→https is a no-op), so
    /// there is no conflict — we intentionally keep both layers' guarantees intact:
    /// the intent layer rejects invalid input early, and the store layer still
    /// enforces https for any future callers that bypass this helper.
    nonisolated static func run(
        url: URL,
        store: any FeedStore
    ) async throws -> String {
        // Validate and normalise before touching the store. This mirrors the UI
        // path in AddFeedView.addFeed() and ensures file://, ftp://, and other
        // unsupported schemes never reach the refresh pipeline.
        let normalizedURL: URL
        do {
            normalizedURL = try FeedURLValidator.normalize(url.absoluteString)
        } catch {
            throw IntentsError.invalidFeedURL
        }

        let snapshot: FeedSnapshot
        do {
            snapshot = try await store.addFeed(url: normalizedURL)
        } catch {
            throw IntentsError.feedCouldNotBeAdded
        }
        return String(localized: "\(snapshot.title.localizedQuoted()) wurde hinzugefügt.")
    }
}
