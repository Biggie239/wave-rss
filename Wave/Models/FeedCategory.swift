import SwiftUI

struct RecommendedFeed: Codable, Hashable {
    let title: String
    let url: String
    let description: String
}

struct FeedCategory: Identifiable {
    /// `name` is unique within a catalog and stable across reloads.
    var id: String { name }
    let name: String
    let icon: String
    let gradient: [Color]
    let feeds: [RecommendedFeed]
}

extension FeedCategory {
    /// `name` is the stable identifier used for selection, scoring and reading stats.
    /// Show `displayName` to the user instead.
    var displayName: LocalizedStringResource {
        Self.displayName(for: name)
    }

    static func displayName(for name: String) -> LocalizedStringResource {
        switch name {
        case "Technologie": "Technologie"
        case "Nachrichten": "Nachrichten"
        case "Design": "Design"
        case "Wissenschaft": "Wissenschaft"
        case "Sport": "Sport"
        case "Unterhaltung": "Unterhaltung"
        case "Sonstiges": "Sonstiges"
        default: LocalizedStringResource(String.LocalizationValue(name))
        }
    }
}
