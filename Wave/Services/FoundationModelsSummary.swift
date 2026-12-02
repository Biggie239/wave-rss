import Foundation

enum ArticleSummaryLanguage {
    static func languageName(for locale: Locale) -> String {
        let languageCode = locale.language.languageCode?.identifier ?? "de"
        switch languageCode {
        case "de": return "German"
        case "en": return "English"
        case "fr": return "French"
        case "es": return "Spanish"
        default: return "German"
        }
    }
}

#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26, *)
@Generable
struct ArticleSummaryOutput {
    @Guide(description: "A concise TL;DR summary of the article in 1-2 sentences. Focus on the main point.")
    var tldr: String

    @Guide(description: "3-5 key takeaways from the article as short bullet point sentences.")
    var keyTakeaways: [String]
}

@available(iOS 26, *)
final class FoundationModelsSummaryProvider {

    static var isModelAvailable: Bool {
        switch SystemLanguageModel.default.availability {
        case .available: return true
        default: return false
        }
    }

    func summarize(text: String) async throws -> (short: String, takeaways: [String]) {
        let languageName = ArticleSummaryLanguage.languageName(for: .current)

        let session = LanguageModelSession {
            "You are a helpful assistant that summarizes articles. Be concise and factual. Always respond in \(languageName)."
        }

        let truncated = truncateForTokenLimit(text, maxWords: 2000)

        let response = try await session.respond(
            to: "Summarize this article in \(languageName):\n\n\(truncated)",
            generating: ArticleSummaryOutput.self
        )

        let output = response.content
        return (short: output.tldr, takeaways: output.keyTakeaways)
    }

    private func truncateForTokenLimit(_ text: String, maxWords: Int) -> String {
        let words = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        if words.count <= maxWords { return text }
        return words.prefix(maxWords).joined(separator: " ")
    }
}
#endif
