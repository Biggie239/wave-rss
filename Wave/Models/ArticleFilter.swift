import SwiftUI

enum ArticleFilter: String, CaseIterable {
    case all = "All"
    case unread = "Unread"
    case starred = "Starred"

    var displayName: String {
        switch self {
        case .all: return String(localized: "Alle")
        case .unread: return String(localized: "Ungelesen")
        case .starred: return String(localized: "Markiert")
        }
    }

    var icon: String {
        switch self {
        case .all: return "tray.full"
        case .unread: return "envelope.badge"
        case .starred: return "star.fill"
        }
    }
}
