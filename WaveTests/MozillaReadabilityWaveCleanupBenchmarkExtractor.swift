import Foundation
@testable import Wave

struct MozillaReadabilityWaveCleanupBenchmarkExtractor {
    private let mozillaExtractor: MozillaReadabilityBenchmarkExtractor
    private let waveExtractor = ArticleExtractor()

    init() throws {
        self.mozillaExtractor = try MozillaReadabilityBenchmarkExtractor()
    }

    func extract(from html: String) throws -> ArticleExtractionBenchmarkResult {
        let mozillaResult = try mozillaExtractor.extract(from: html)
        let fragment = (mozillaResult.contentHTML ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        guard !fragment.isEmpty else {
            return mozillaResult
        }

        let wrappedFragment = """
        <html>
          <body>
            <article class="mozilla-readability-fragment">
              \(fragment)
            </article>
          </body>
        </html>
        """

        let waveResult = waveExtractor.extractBestResult(from: wrappedFragment)
        let resolvedText = waveResult.content.isEmpty ? mozillaResult.textContent : waveResult.content
        let resolvedHTML = waveResult.contentHTML?.isEmpty == false ? waveResult.contentHTML : mozillaResult.contentHTML

        return ArticleExtractionBenchmarkResult(
            textContent: resolvedText,
            contentHTML: resolvedHTML,
            errorDescription: mozillaResult.errorDescription
        )
    }
}
