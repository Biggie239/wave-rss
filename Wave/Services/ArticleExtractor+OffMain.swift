import Foundation

extension ArticleExtractor {
    /// CPU-heavy SwiftSoup/Readability work for `ArticleFullTextService`.
    /// Static `@concurrent` hop so persist stays on Main/`ModelContext`
    /// without sending an extractor instance across isolation.
    struct OffMainExtraction: Sendable {
        let result: ArticleExtractionResult
        let highResImage: URL?
        let readingMinutes: Int?
    }

    struct OffMainExtractionRequest: Sendable {
        let html: String
        let sourceURL: URL?
        let feedContentEncoded: String?
        let feedSummary: String?
        let articleTitle: String?
        let extractHighResImage: Bool
    }

    @concurrent
    static func extractOffMain(_ request: OffMainExtractionRequest) async throws -> OffMainExtraction {
        try Task.checkCancellation()
        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(
            from: request.html,
            sourceURL: request.sourceURL,
            feedContentEncoded: request.feedContentEncoded,
            feedSummary: request.feedSummary,
            articleTitle: request.articleTitle
        )
        try Task.checkCancellation()
        let image = request.extractHighResImage
            ? extractor.extractHighResImage(from: request.html)
            : nil
        let minutes = result.content.isEmpty ? nil : extractor.calculateReadingTime(result.content)
        return OffMainExtraction(result: result, highResImage: image, readingMinutes: minutes)
    }
}
