import SwiftUI
import SwiftData

/// Value-based navigation inside the Feeds tab folder hierarchy (B-018).
///
/// View-builder `NavigationLink { … }` from folder → „Alle“ is torn down when
/// unread badges refresh after `markAsRead`, which pops the Reader. Typed path
/// values survive that parent re-render. Per-feed pushes use `RSSFeed` via
/// `feedArticleListDestination()` (B-019) — same path as unfoldered feeds, no
/// extra ID→model `@Query` hop.
nonisolated enum FeedsFolderRoute: Hashable, Sendable {
    case folder(UUID)
    case allArticles(UUID)
}

extension View {
    /// Registers folder / folder-all destinations on the hosting
    /// `NavigationStack` (iPhone Feeds tab and iPad detail stacks that can show
    /// `FolderArticlesView`). Feed rows use `RSSFeed` + `feedArticleListDestination()`.
    func feedsFolderDestination() -> some View {
        modifier(FeedsFolderDestinationModifier())
    }
}

/// Same environment gap as feed pushes: folder article lists must keep the
/// three-column selection, or article taps never reach the reader column.
private struct FeedsFolderDestinationModifier: ViewModifier {
    @Environment(\.iPadArticleSelection) private var articleSelection
    @Environment(\.iPadReadingInsights) private var readingInsights

    func body(content: Content) -> some View {
        content.navigationDestination(for: FeedsFolderRoute.self) { route in
            FeedsFolderDestinationContent(route: route)
                .environment(\.iPadArticleSelection, articleSelection)
                .environment(\.iPadReadingInsights, readingInsights)
        }
    }
}

private struct FeedsFolderDestinationContent: View {
    let route: FeedsFolderRoute

    var body: some View {
        switch route {
        case .folder(let folderID):
            FolderIDResolvedView(folderID: folderID) { folder in
                FolderArticlesView(folder: folder)
            }
        case .allArticles(let folderID):
            FolderIDResolvedView(folderID: folderID) { folder in
                FolderAllArticlesView(folder: folder)
            }
        }
    }
}

// MARK: - ID → model resolvers

private struct FolderIDResolvedView<Content: View>: View {
    let folderID: UUID
    @ViewBuilder let content: (Folder) -> Content
    @Query private var folders: [Folder]

    init(folderID: UUID, @ViewBuilder content: @escaping (Folder) -> Content) {
        self.folderID = folderID
        self.content = content
        let matchedID = folderID
        _folders = Query(filter: #Predicate<Folder> { $0.id == matchedID })
    }

    var body: some View {
        if let folder = folders.first {
            content(folder)
        } else {
            ContentUnavailableView(
                String(localized: "Ordner nicht gefunden"),
                systemImage: "folder"
            )
        }
    }
}
