import AppIntents

/// App Intents entity representing an RSS feed subscription.
///
/// **Isolation:** not type-`nonisolated` — mutable `@Property` fields cannot
/// carry that attribute under MainActor-default isolation / Swift 6.
/// Queries remain method-level `nonisolated` as before.
struct FeedEntity: AppEntity, Identifiable {
    var id: UUID

    @Property(title: "Titel")
    var title: String

    init(_ snapshot: FeedSnapshot) {
        self.id = snapshot.id
        self.title = snapshot.title
    }

    // MARK: - AppEntity

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Feed"

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }

    static let defaultQuery = FeedEntityQuery()
}

// MARK: - Query

/// Resolves `FeedEntity` values for the system's entity picker.
///
/// Same dependency and isolation shape as `ArticleEntityQuery`: the concrete
/// `CurrentContainerArticleStore` is used as the `@Dependency` type, and
/// each protocol-required method is individually `nonisolated` rather than
/// applying `nonisolated` at the type level (which would conflict with the
/// mutable `@Dependency var store` in Swift 6 strict-concurrency mode).
/// Static helpers carry the testable logic.
struct FeedEntityQuery: EntityQuery {

    @Dependency
    var store: CurrentContainerArticleStore

    // MARK: - EntityQuery

    nonisolated func entities(for identifiers: [UUID]) async throws -> [FeedEntity] {
        try await Self.resolveEntities(for: identifiers, store: store)
    }

    nonisolated func suggestedEntities() async throws -> [FeedEntity] {
        try await Self.suggestEntities(store: store)
    }

    // MARK: - Testable static helpers

    nonisolated static func resolveEntities(
        for identifiers: [UUID],
        store: any FeedStore
    ) async throws -> [FeedEntity] {
        guard !identifiers.isEmpty else { return [] }
        let snapshots = try await store.feeds(ids: identifiers)
        let byID = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.id, $0) })
        return identifiers.compactMap { id in byID[id].map(FeedEntity.init) }
    }

    nonisolated static func suggestEntities(store: any FeedStore) async throws -> [FeedEntity] {
        try await store.allFeeds().map(FeedEntity.init)
    }
}
