import Foundation
import SwiftData

@Model
final class ReadingStats {
    var id: UUID = UUID()
    /// Date of this stat entry (day granularity — stored as start of day)
    var date: Date = Date()
    var articlesRead: Int = 0
    var readingMinutes: Int = 0
    /// Categories read — JSON-encoded [String: Int]
    var categoriesData: Data?

    init(date: Date = Date()) {
        self.id = UUID()
        self.date = Calendar.current.startOfDay(for: date)
        self.articlesRead = 0
        self.readingMinutes = 0
    }

    var categories: [String: Int] {
        get {
            guard let data = categoriesData else { return [:] }
            return (try? JSONDecoder().decode([String: Int].self, from: data)) ?? [:]
        }
        set {
            categoriesData = try? JSONEncoder().encode(newValue)
        }
    }

    func recordArticle(readingMinutes: Int, category: String?) {
        self.articlesRead += 1
        self.readingMinutes += readingMinutes
        if let category {
            var cats = categories
            cats[category, default: 0] += 1
            categories = cats
        }
    }
}
