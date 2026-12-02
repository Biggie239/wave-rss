import SwiftUI

extension View {
    /// Registers the feed → article-list destination on the hosting
    /// `NavigationStack` (iPhone Feeds tab and iPad stacks that can push a feed).
    /// Register once at the stack — do not also attach under `FeedsTabView` /
    /// `FolderArticlesView` (undefined with two destinations for `RSSFeed`).
    func feedArticleListDestination() -> some View {
        modifier(FeedArticleListDestinationModifier())
    }
}

/// Pushed feed lists do not inherit the content column's article-selection
/// environment. Re-apply it so a tap selects the three-column reader instead
/// of a `NavigationLink` with no reader destination.
private struct FeedArticleListDestinationModifier: ViewModifier {
    @Environment(\.iPadArticleSelection) private var articleSelection
    @Environment(\.iPadReadingInsights) private var readingInsights

    func body(content: Content) -> some View {
        content.navigationDestination(for: RSSFeed.self) { feed in
            ArticleListView(feed: feed)
                .environment(\.iPadArticleSelection, articleSelection)
                .environment(\.iPadReadingInsights, readingInsights)
        }
    }
}
