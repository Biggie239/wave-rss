import Foundation

/// Pure VoiceOver announcement builder for article cards.
/// Keeps read-state / flag / progress composition testable without SwiftUI.
enum ArticleCardAccessibilityValue {
    /// Builds the accessibility value for an article card (read flags + optional progress).
    static func make(
        isRead: Bool,
        isStarred: Bool,
        isReadLater: Bool,
        isDownloaded: Bool,
        readingProgress: Double?
    ) -> String {
        var parts: [String] = [
            isRead
                ? String(localized: "Gelesen")
                : String(localized: "Ungelesen")
        ]
        if isStarred {
            parts.append(String(localized: "Favorit"))
        }
        if isReadLater {
            parts.append(String(localized: "Später lesen"))
        }
        if isDownloaded {
            parts.append(String(localized: "Heruntergeladen"))
        }
        if let progress = readingProgress, includesProgress(progress) {
            let percent = Int(progress * 100)
            let format = String(localized: "%lld Prozent gelesen")
            parts.append(String(format: format, locale: .current, percent))
        }
        return parts.joined(separator: ", ")
    }

    /// Progress is announced only while visibly in-progress (matches the card UI band).
    static func includesProgress(_ progress: Double) -> Bool {
        progress > 0.05 && progress < 0.95
    }
}
