import Foundation
import NaturalLanguage

@MainActor
final class ArticleSummaryService {

    enum SummaryError: Error, LocalizedError {
        case noContent
        case generationFailed

        var errorDescription: String? {
            switch self {
            case .noContent: return "No article content available"
            case .generationFailed: return "Summary generation failed"
            }
        }
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional.
    nonisolated deinit { }

    /// Generate summary for an article using best available method
    func generateSummary(for article: Article) async throws -> (short: String, takeaways: [String]) {
        guard let content = article.fullContent, !content.isEmpty else {
            throw SummaryError.noContent
        }

        let plainText = stripHTML(content)
        guard !plainText.isEmpty else { throw SummaryError.noContent }

        // Try Foundation Models first (iOS 26+)
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            if FoundationModelsSummaryProvider.isModelAvailable {
                do {
                    let provider = FoundationModelsSummaryProvider()
                    return try await provider.summarize(text: plainText)
                } catch {
                    // Fall through to extractive
                }
            }
        }
        #endif

        // Fallback: extractive NLP summarization
        return extractiveSummary(from: plainText)
    }

    /// Whether any summarization method is available
    var isAvailable: Bool { true }

    /// Whether generative (Foundation Models) summarization is available
    var isGenerativeAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            return FoundationModelsSummaryProvider.isModelAvailable
        }
        #endif
        return false
    }

    // MARK: - Extractive NLP Summarization

    func extractiveSummary(from text: String) -> (short: String, takeaways: [String]) {
        let sentences = tokenizeSentences(text)
        guard sentences.count >= 2 else {
            return (short: text.prefix(200).description, takeaways: sentences)
        }

        let scored = scoreSentences(sentences)

        // TL;DR: top 2 sentences by score, in original document order
        let topForSummary = scored.sorted { $0.score > $1.score }.prefix(2)
        let summaryIndices = Set(topForSummary.map(\.index))
        let summarySentences = scored
            .filter { summaryIndices.contains($0.index) }
            .sorted { $0.index < $1.index }
            .map(\.sentence)
        let short = summarySentences.joined(separator: " ")

        // Key takeaways: top 3-5 sentences by score, in original order
        let takeawayCount = min(5, max(3, sentences.count / 4))
        let topForTakeaways = scored.sorted { $0.score > $1.score }
            .prefix(takeawayCount)
            .sorted { $0.index < $1.index }
            .map(\.sentence)

        return (short: short, takeaways: Array(topForTakeaways))
    }

    // MARK: - NLP Helpers

    private func tokenizeSentences(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let raw = tokenizer.tokens(for: text.startIndex..<text.endIndex).map {
            String(text[$0]).trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        return Self.mergingAbbreviationSplits(raw)
            .filter { $0.count > 10 } // Skip very short fragments
    }

    /// Abbreviations that practically never end a sentence; `NLTokenizer`
    /// still cuts behind them when a capitalised word follows.
    private static let nonTerminalAbbreviation = /(?i)(^|[\s(])(e\.g\.|i\.e\.|z\.\s?B\.|d\.\s?h\.|u\.\s?a\.|bzw\.|ca\.|vs\.)$/

    /// "a.m." / "p.m." may or may not end a sentence, so the next fragment decides.
    private static let timeOfDayAbbreviation = /(?i)(^|[\s(])\d{1,2}(:\d{2})?\s?(a\.m\.|p\.m\.)$/

    /// What typically follows a time of day inside the same sentence: a known
    /// time zone ("EDT"), a weekday, or a lowercase continuation. Deliberately
    /// narrow: any other capitalised start ("NASA announced …") keeps the
    /// sentence boundary, because a wrongly kept boundary only shortens a
    /// sentence while a wrong merge fuses two statements.
    private static let timeOfDayContinuation = /^(?:(?:UTC|GMT|ET|EST|EDT|CT|CST|CDT|MT|MST|MDT|PT|PST|PDT|AKST|AKDT|HST|BST|CET|CEST|MEZ|MESZ|IST|JST|AEST|AEDT)\b|(?i:mon|tues|wednes|thurs|fri|satur|sun)day\b|\p{Ll})/

    /// Whether the tokenizer cut one sentence into `previous` and `next` (B-050).
    /// Keeps the boundary whenever the evidence is ambiguous.
    static func shouldMerge(_ previous: String, with next: String) -> Bool {
        if previous.contains(nonTerminalAbbreviation) { return true }
        if previous.contains(timeOfDayAbbreviation) { return next.contains(timeOfDayContinuation) }
        return false
    }

    /// Re-joins fragments the tokenizer cut off behind an abbreviation.
    static func mergingAbbreviationSplits(_ sentences: [String]) -> [String] {
        var merged: [String] = []
        for sentence in sentences {
            if let last = merged.last, shouldMerge(last, with: sentence) {
                merged[merged.count - 1] = last + " " + sentence
            } else {
                merged.append(sentence)
            }
        }
        return merged
    }

    private struct ScoredSentence {
        let index: Int
        let sentence: String
        let score: Double
    }

    private func scoreSentences(_ sentences: [String]) -> [ScoredSentence] {
        // Build word frequency map (words > 3 chars to skip stopwords)
        let allWords = sentences.joined(separator: " ")
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { $0.count > 3 }
        let wordFreq = Dictionary(allWords.map { ($0, 1) }, uniquingKeysWith: +)
        let maxFreq = Double(wordFreq.values.max() ?? 1)

        return sentences.enumerated().map { index, sentence in
            var score = 0.0

            // Position bonus: earlier sentences are more likely to be important
            let positionRatio = Double(index) / Double(max(sentences.count, 1))
            if positionRatio < 0.2 { score += 0.3 }
            else if positionRatio < 0.4 { score += 0.1 }

            // Word frequency score: sentences with common topic words score higher
            let words = sentence.lowercased()
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { $0.count > 3 }
            let freqScore = words.reduce(0.0) { sum, word in
                sum + (Double(wordFreq[word] ?? 0) / maxFreq)
            } / Double(max(words.count, 1))
            score += freqScore * 0.5

            // Length: penalize very short or very long sentences
            if words.count < 5 { score -= 0.2 }
            if words.count > 40 { score -= 0.1 }

            return ScoredSentence(index: index, sentence: sentence, score: score)
        }
    }

    private func stripHTML(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
