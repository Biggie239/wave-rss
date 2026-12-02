import Testing
import Foundation
@testable import Wave

struct ReadingTimeTests {
    @Test func readingTimeCalculation() {
        let extractor = ArticleExtractor()

        let words200 = Array(repeating: "word", count: 200).joined(separator: " ")
        #expect(extractor.calculateReadingTime(words200) == 1)

        let words400 = Array(repeating: "word", count: 400).joined(separator: " ")
        #expect(extractor.calculateReadingTime(words400) == 2)

        #expect(extractor.calculateReadingTime("short") == 1)
        #expect(extractor.calculateReadingTime("") == 1)
    }
}
