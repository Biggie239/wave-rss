import AppIntents
import Foundation

/// Donates matching App Intents after successful **in-app** actions so Siri
/// Suggestions / Spotlight can learn from UI taps.
///
/// App Intents does **not** auto-donate in-app UI. Never call these from an
/// intent's `perform()` — the system already donates intents it runs itself.
///
/// When the matching intent returns a dialog, donate via
/// `donate(intent:result:)` so prediction learns the outcome, not only the
/// invocation.
enum AppIntentDonation {

    /// After the user marks one article as read in the app UI.
    static func donateMarkAsRead(
        articleID: UUID,
        title: String,
        feedName: String,
        link: URL?
    ) {
        let intent = MarkAsReadIntent()
        intent.article = ArticleEntity(
            ArticleSnapshot(
                id: articleID,
                title: title,
                feedName: feedName,
                isRead: true,
                isReadLater: false,
                link: ArticleSnapshot.shareableLink(link)
            )
        )
        let dialogText = String(localized: "\(title.localizedQuoted()) als gelesen markiert.")
        Task {
            try? await IntentDonationManager.shared.donate(
                intent: intent,
                result: .result(dialog: IntentDialog("\(dialogText)"))
            )
        }
    }

    /// After the user saves an article for later in the app UI (not on remove).
    static func donateSaveArticle(
        articleID: UUID,
        title: String,
        feedName: String,
        isRead: Bool,
        link: URL?
    ) {
        let intent = SaveArticleIntent()
        intent.article = ArticleEntity(
            ArticleSnapshot(
                id: articleID,
                title: title,
                feedName: feedName,
                isRead: isRead,
                isReadLater: true,
                link: ArticleSnapshot.shareableLink(link)
            )
        )
        let dialogText = String(localized: "\(title.localizedQuoted()) für später gespeichert.")
        Task {
            try? await IntentDonationManager.shared.donate(
                intent: intent,
                result: .result(dialog: IntentDialog("\(dialogText)"))
            )
        }
    }

    /// After the user successfully adds a feed subscription in the app UI.
    static func donateAddFeed(url: URL, title: String) {
        let intent = AddFeedIntent()
        intent.url = url
        let dialogText = String(localized: "\(title.localizedQuoted()) wurde hinzugefügt.")
        Task {
            try? await IntentDonationManager.shared.donate(
                intent: intent,
                result: .result(dialog: IntentDialog("\(dialogText)"))
            )
        }
    }
}
