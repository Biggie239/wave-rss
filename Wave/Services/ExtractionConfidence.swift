import Foundation

nonisolated enum ExtractionConfidenceTier: String, Codable, Sendable {
    case high
    case medium
    case low
}

nonisolated enum ExtractionConfidenceReason: String, Codable, Sendable {
    case suspiciousPhrases
    case chromeLikeBlocks
    case listHeavyStructure
    case weakParagraphCoverage
    case fullTextMismatch
    case extractionErrorPresent
}

nonisolated struct ExtractionConfidenceMetrics: Codable, Equatable, Sendable {
    let suspiciousPhraseHits: Int
    let suspiciousBlockCount: Int
    let paragraphCount: Int
    let listCount: Int
    let totalBlockCount: Int
    let linkDensityEstimate: Double
}

nonisolated struct ExtractionConfidenceReport: Codable, Equatable, Sendable {
    let score: Double
    let tier: ExtractionConfidenceTier
    let reasons: [ExtractionConfidenceReason]
    let metrics: ExtractionConfidenceMetrics
}
