import SwiftUI

extension View {
    /// Registers the article → reader navigation destination on the hosting
    /// `NavigationStack` (iPhone tabs and iPad two-column layout). iPad
    /// three-column mode uses column selection instead and must not register
    /// a second `Article` destination on the content stack.
    func articleReaderDestination() -> some View {
        modifier(ArticleReaderDestinationModifier())
    }
}

/// Pushed readers do not inherit the scene's continuity store. Re-apply it so
/// this window, and not another, records the opened article.
private struct ArticleReaderDestinationModifier: ViewModifier {
    @Environment(\.layoutContinuity) private var layoutContinuity

    func body(content: Content) -> some View {
        content.navigationDestination(for: Article.self) { article in
            ReaderView(article: article)
                .environment(\.layoutContinuity, layoutContinuity)
        }
    }
}
