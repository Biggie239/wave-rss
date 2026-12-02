import Testing
import Foundation
@testable import Wave

@MainActor
struct FeedCategoryDisplayNameTests {
    private func english(_ resource: LocalizedStringResource) -> String {
        var resource = resource
        resource.locale = Locale(identifier: "en")
        return String(localized: resource)
    }

    @Test func everyCatalogCategoryHasAnEnglishName() throws {
        let expected = [
            "Technologie": "Technology",
            "Nachrichten": "News",
            "Design": "Design",
            "Wissenschaft": "Science",
            "Sport": "Sports",
            "Unterhaltung": "Entertainment",
        ]
        let categories = FeedRecommendationService.loadRecommendations()
        try #require(!categories.isEmpty)

        for category in categories {
            #expect(english(category.displayName) == expected[category.name], "\(category.name)")
        }
    }

    @Test func readingStatsFallbackCategoryIsTranslated() {
        #expect(english(FeedCategory.displayName(for: "Sonstiges")) == "Other")
    }

    @Test func unknownNameIsShownUnchanged() {
        #expect(english(FeedCategory.displayName(for: "Podcasts XYZ")) == "Podcasts XYZ")
    }
}
