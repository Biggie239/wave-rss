import Foundation
import SwiftData

@Model
final class ReadingProfile {
    var id: UUID = UUID()
    /// Category weights — JSON-encoded [String: Double]
    var categoryWeightsData: Data?
    var totalArticlesRead: Int = 0
    var updatedAt: Date = Date()

    init() {
        self.id = UUID()
        self.totalArticlesRead = 0
        self.updatedAt = Date()
    }

    var categoryWeights: [String: Double] {
        get {
            guard let data = categoryWeightsData else { return [:] }
            return (try? JSONDecoder().decode([String: Double].self, from: data)) ?? [:]
        }
        set {
            categoryWeightsData = try? JSONEncoder().encode(newValue)
        }
    }

    func recordReading(category: String) {
        var weights = categoryWeights
        weights[category, default: 0] += 1.0
        categoryWeights = weights
        totalArticlesRead += 1
        updatedAt = Date()
    }

    var rankedCategories: [(category: String, weight: Double)] {
        categoryWeights.sorted { $0.value > $1.value }.map { (category: $0.key, weight: $0.value) }
    }
}
