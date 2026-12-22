import AppIntents
import CoreSpotlight
import CoreTransferable

/// App Intents entity representing a single RSS article.
///
/// Only the fields needed for intent parameter display are projected here —
/// the full `Article` `@Model` object never crosses the store boundary.
/// `@Property` exposes title / feed / read state to Shortcuts Find & filters.
///
/// **Isolation:** not type-`nonisolated` — mutable `@Property` fields cannot
/// carry that attribute under MainActor-default isolation / Swift 6.
/// Queries remain method-level `nonisolated` as before.
struct ArticleEntity: AppEntity, Identifiable {
    var id: UUID

    @Property(title: "Titel")
    var title: String

    @Property(title: "Feed-Name")
    var feedName: String

    @Property(title: "Gelesen")
    var isRead: Bool

    @Property(title: "Für später gespeichert")
    var isReadLater: Bool

    @Property(title: "Artikel-Link")
    var link: URL?

    init(_ snapshot: ArticleSnapshot) {
        self.id = snapshot.id
        self.title = snapshot.title
        self.feedName = snapshot.feedName
        self.isRead = snapshot.isRead
        self.isReadLater = snapshot.isReadLater
        // Every path into the entity is checked here, whoever built the
        // snapshot (B-107).
        self.link = ArticleSnapshot.shareableLink(snapshot.link)
    }

    // MARK: - AppEntity

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Artikel"

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(feedName)")
    }

    static let defaultQuery = ArticleEntityQuery()
}

// MARK: - Sharing

/// Lets Siri and Shortcuts hand an article to other apps, for example "send
/// this article to Notes": as text with title and link, and as its web link.
/// Articles without a real link only offer their title as text. The link
/// is checked again on the way out, so a value set after creation cannot
/// slip through.
///
/// **Text comes first:** Shortcuts writes the first representation to a file
/// when it passes the article on. A URL becomes a binary property list there,
/// which Notes shows as an unreadable attachment (device check 2026-12-21).
/// Text arrives as a file too; `ArticleTitleAndLinkIntent` returns a `String`.
extension ArticleEntity: Transferable {
    nonisolated static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.shareText)
        ProxyRepresentation(exporting: { (entity: ArticleEntity) -> URL in
            guard let link = entity.sharedLink else { throw ArticleShareError.noLink }
            return link
        })
        .exportingCondition { $0.sharedLink != nil }
    }

    /// The link as it may leave the app, or nil.
    nonisolated var sharedLink: URL? {
        ArticleSnapshot.shareableLink(link)
    }

    /// Title and link on separate lines; the title alone without a link.
    nonisolated var shareText: String {
        guard let sharedLink else { return title }
        return "\(title)\n\(sharedLink.absoluteString)"
    }
}

nonisolated enum ArticleShareError: Error {
    case noLink
}

// MARK: - Spotlight

extension ArticleEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = title
        attributes.contentDescription = feedName
        return attributes
    }
}

// MARK: - Query

/// Resolves `ArticleEntity` values for the system's entity picker, Siri
/// disambiguation, and the Shortcuts parameter UI.
///
/// **Dependency shape:** `@Dependency` requires a concrete `Sendable` type
/// (the generic constraint is `AppDependency<Value> where Value : Sendable`).
/// Registering `any ArticleStore` as the type parameter would produce an
/// existential as the dependency key, which doesn't work well with the
/// `AppDependencyManager` key-matching mechanism. The concrete
/// `CurrentContainerArticleStore` is therefore used directly here; the
/// `ArticleStore` *protocol* is still the boundary every other consumer
/// (tests, future alternative implementations) interacts with.
///
/// **Testability:** tests call the static helpers directly, passing any
/// `ArticleStore` conformer (e.g. `InMemoryArticleStore`), without
/// involving `AppDependencyManager`. The query struct is a thin shell that
/// forwards to those helpers.
///
/// **Isolation:** the type is NOT `nonisolated` because the mutable
/// `@Dependency var store` stored property cannot carry that attribute in
/// Swift 6 strict-concurrency mode. Instead, each protocol-required method
/// is individually marked `nonisolated` — App Intents calls them from a
/// non-isolated async context, and they satisfy the requirements fine.
struct ArticleEntityQuery: EntityStringQuery {

    @Dependency
    var store: CurrentContainerArticleStore

    // MARK: - EntityStringQuery

    nonisolated func entities(for identifiers: [UUID]) async throws -> [ArticleEntity] {
        try await Self.resolveEntities(for: identifiers, store: store)
    }

    nonisolated func entities(matching string: String) async throws -> [ArticleEntity] {
        try await Self.matchEntities(matching: string, store: store)
    }

    nonisolated func suggestedEntities() async throws -> [ArticleEntity] {
        try await Self.suggestEntities(store: store)
    }

    // MARK: - Testable static helpers

    /// Cap for free-text matches: enough for Siri/Shortcuts disambiguation
    /// without materialising a whole library on broad terms.
    nonisolated static let searchLimit = 25
    /// Cap for proactive suggestions (Shortcuts picker, Siri offers).
    nonisolated static let suggestionLimit = 10

    nonisolated static func resolveEntities(
        for identifiers: [UUID],
        store: any ArticleStore
    ) async throws -> [ArticleEntity] {
        guard !identifiers.isEmpty else { return [] }
        let snapshots = try await store.articles(ids: identifiers)
        let byID = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.id, $0) })
        // Preserve request order; drop identifiers the store no longer knows.
        return identifiers.compactMap { id in byID[id].map(ArticleEntity.init) }
    }

    nonisolated static func matchEntities(
        matching string: String,
        store: any ArticleStore
    ) async throws -> [ArticleEntity] {
        // An empty pattern would match every article via
        // localizedStandardContains — return nothing instead; Siri sends
        // empty strings during voice disambiguation.
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try await store.searchArticles(matching: trimmed, limit: searchLimit).map(ArticleEntity.init)
    }

    nonisolated static func suggestEntities(store: any ArticleStore) async throws -> [ArticleEntity] {
        try await store.unreadArticles(limit: suggestionLimit).map(ArticleEntity.init)
    }
}
