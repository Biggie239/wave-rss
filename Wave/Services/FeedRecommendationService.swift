import SwiftUI

/// The recommended-feed catalog. One list per supported language, each with
/// the same five categories; readers of other languages get the English one.
enum FeedRecommendationService {
    nonisolated static let englishLanguage = "en"
    nonisolated static let catalogLanguages = ["de", englishLanguage, "es", "fr"]

    private struct CodableCategory: Codable {
        let name: String
        let icon: String
        let gradientColors: [String]
        let feeds: [RecommendedFeed]
    }

    private static var cache: [String: [FeedCategory]] = [:]

    /// Catalog matching the app language, falling back to English.
    static func catalogLanguage(
        preferredLocalizations: [String] = Bundle.main.preferredLocalizations
    ) -> String {
        let codes = preferredLocalizations.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
        return codes.first { catalogLanguages.contains($0) } ?? englishLanguage
    }

    /// The English list is only an extra for readers whose own list is not
    /// English already.
    static var offersEnglishAddition: Bool {
        catalogLanguage() != englishLanguage
    }

    static var includesEnglishByPreference: Bool {
        UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.recommendedFeedsIncludeEnglish)
    }

    /// Categories for the reader's language. With `includingEnglish`, the
    /// English feeds of each category follow the local ones.
    static func loadRecommendations(
        language: String = catalogLanguage(),
        includingEnglish: Bool = includesEnglishByPreference
    ) -> [FeedCategory] {
        let local = loadCatalog(language: language)
        guard includingEnglish, language != englishLanguage else { return local }

        let english = Dictionary(uniqueKeysWithValues: loadCatalog(language: englishLanguage).map { ($0.name, $0.feeds) })
        return local.map { category in
            let localURLs = Set(category.feeds.map(\.url))
            let additions = (english[category.name] ?? []).filter { !localURLs.contains($0.url) }
            return FeedCategory(
                name: category.name,
                icon: category.icon,
                gradient: category.gradient,
                feeds: category.feeds + additions
            )
        }
    }

    private static var categoryByFeedKey: [String: String]?

    /// Category of a feed that ships in any of the catalogs, whatever the
    /// app language. `nil` for feeds the reader found elsewhere.
    static func catalogCategory(forFeedURL url: URL) -> String? {
        let lookup = categoryByFeedKey ?? {
            var built: [String: String] = [:]
            for language in catalogLanguages {
                for category in loadCatalog(language: language) {
                    for feed in category.feeds {
                        built[FeedRecommendationEngine.normalisedKey(from: feed.url)] = category.name
                    }
                }
            }
            categoryByFeedKey = built
            return built
        }()
        return lookup[FeedRecommendationEngine.normalisedKey(from: url.absoluteString)]
    }

    static func loadCatalog(language: String) -> [FeedCategory] {
        if let cached = cache[language] { return cached }
        guard let url = Bundle.main.url(forResource: "RecommendedFeeds-\(language)", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let categories = try? JSONDecoder().decode([CodableCategory].self, from: data) else {
            return []
        }

        let catalog = categories.map { category in
            FeedCategory(
                name: category.name,
                icon: category.icon,
                gradient: category.gradientColors.map { colorFromString($0) },
                feeds: category.feeds
            )
        }
        cache[language] = catalog
        return catalog
    }

    private static func colorFromString(_ name: String) -> Color {
        switch name.lowercased() {
        case "blue": return .blue
        case "cyan": return .cyan
        case "red": return .red
        case "orange": return .orange
        case "purple": return .purple
        case "pink": return .pink
        case "green": return .green
        case "mint": return .mint
        case "yellow": return .yellow
        case "indigo": return .indigo
        default: return .gray
        }
    }
}
