import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct ReadingProfileTests {
    @Test func recordReadingIncrementsWeight() {
        let profile = ReadingProfile()
        profile.recordReading(category: "Tech")
        profile.recordReading(category: "Tech")
        profile.recordReading(category: "News")

        #expect(profile.categoryWeights["Tech"] == 2.0)
        #expect(profile.categoryWeights["News"] == 1.0)
        #expect(profile.totalArticlesRead == 3)
    }

    @Test func rankedCategoriesOrder() {
        let profile = ReadingProfile()
        profile.recordReading(category: "News")
        profile.recordReading(category: "Tech")
        profile.recordReading(category: "Tech")
        profile.recordReading(category: "Tech")

        let ranked = profile.rankedCategories
        #expect(ranked.first?.category == "Tech")
        #expect(ranked.last?.category == "News")
    }

    @Test func emptyProfileHasNoWeights() {
        let profile = ReadingProfile()
        #expect(profile.categoryWeights.isEmpty)
        #expect(profile.totalArticlesRead == 0)
    }

    @Test func categoryWeightsRoundtrip() {
        let profile = ReadingProfile()
        profile.categoryWeights = ["A": 5.0, "B": 3.0]
        let decoded = profile.categoryWeights
        #expect(decoded["A"] == 5.0)
        #expect(decoded["B"] == 3.0)
    }
}
