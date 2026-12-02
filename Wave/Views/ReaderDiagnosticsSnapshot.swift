import Foundation

struct ReaderDiagnosticsSnapshot: Equatable {
    let mode: ReaderContentMode
    let confidenceReport: ExtractionConfidenceReport?
    let extractionError: ExtractionError?
    let hasFullContent: Bool
    let hasStructuredBlocks: Bool

    var compactLabel: String {
        if let confidenceReport {
            let percentage = Int((confidenceReport.score * 100).rounded())
            return "\(mode.debugLabel) • \(confidenceReport.tier.rawValue) • \(percentage)%"
        }

        return "\(mode.debugLabel) • no-confidence"
    }

    var detailLines: [String] {
        var lines: [String] = [
            "error: \(extractionError.debugLabel)",
            "content: full=\(hasFullContent) blocks=\(hasStructuredBlocks)"
        ]

        if let confidenceReport {
            lines.append("confidence: score=\(confidenceReport.debugScore) tier=\(confidenceReport.tier.rawValue)")
            lines.append(
                "metrics: blocks=\(confidenceReport.metrics.totalBlockCount) paragraphs=\(confidenceReport.metrics.paragraphCount) lists=\(confidenceReport.metrics.listCount) suspicious=\(confidenceReport.metrics.suspiciousPhraseHits)"
            )
            lines.append("reasons: \(confidenceReport.reasonSummary)")
        } else {
            lines.append("confidence: unavailable")
            lines.append("metrics: unavailable")
            lines.append("reasons: unavailable")
        }

        return lines
    }

    var logMessage: String {
        ([compactLabel] + detailLines).joined(separator: " | ")
    }
}

private extension ReaderContentMode {
    var debugLabel: String {
        switch self {
        case .structured:
            return "structured"
        case .plainText:
            return "plain-text"
        case .previewOnly:
            return "preview"
        case .degradedFallback:
            return "degraded"
        }
    }
}

private extension ExtractionConfidenceReport {
    var debugScore: String {
        String(format: "%.2f", score)
    }

    var reasonSummary: String {
        let labels = reasons.map(\.debugLabel)
        return labels.isEmpty ? "clean" : labels.joined(separator: ", ")
    }
}

private extension ExtractionConfidenceReason {
    var debugLabel: String {
        switch self {
        case .suspiciousPhrases:
            return "suspicious-phrases"
        case .chromeLikeBlocks:
            return "chrome-like-blocks"
        case .listHeavyStructure:
            return "list-heavy-structure"
        case .weakParagraphCoverage:
            return "weak-paragraph-coverage"
        case .fullTextMismatch:
            return "full-text-mismatch"
        case .extractionErrorPresent:
            return "extraction-error-present"
        }
    }
}

private extension Optional where Wrapped == ExtractionError {
    var debugLabel: String {
        switch self {
        case nil, .some(.none):
            return "none"
        case .some(let error):
            return error.rawValue
        }
    }
}
