import SwiftUI
import SwiftData

struct ArticleSwipeActions: ViewModifier {
    let article: Article
    let feedManager: FeedManager?

    private var markReadActionName: String {
        article.isRead
            ? String(localized: "Als ungelesen markieren")
            : String(localized: "Als gelesen markieren")
    }

    private var readLaterActionName: String {
        article.isReadLater
            ? String(localized: "Von Später lesen entfernen")
            : String(localized: "Später lesen")
    }

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    try? feedManager?.toggleReadLater(article)
                } label: {
                    Label(
                        readLaterActionName,
                        systemImage: article.isReadLater ? "bookmark.slash" : "bookmark"
                    )
                }
                .tint(DesignTokens.Colors.accent)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button {
                    toggleReadState()
                } label: {
                    Label(
                        markReadActionName,
                        systemImage: article.isRead ? "envelope.badge" : "envelope.open"
                    )
                }
                .tint(.gray)
            }
            // VoiceOver rotor / custom actions mirror the swipe affordances
            // (swipe itself is hard to discover with VoiceOver alone).
            .accessibilityAction(named: Text(markReadActionName)) {
                toggleReadState()
            }
            .accessibilityAction(named: Text(readLaterActionName)) {
                try? feedManager?.toggleReadLater(article)
            }
    }

    private func toggleReadState() {
        if article.isRead {
            try? feedManager?.markAsUnread(article)
        } else {
            try? feedManager?.markAsRead(article)
        }
    }
}

extension View {
    func articleSwipeActions(article: Article, feedManager: FeedManager?) -> some View {
        modifier(ArticleSwipeActions(article: article, feedManager: feedManager))
    }
}
