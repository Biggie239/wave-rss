import Foundation

enum ReaderContentMode: Equatable {
    case structured
    case plainText
    case previewOnly
    case degradedFallback
}

struct ReaderContentPresentationPolicy {
    static func contentMode(
        hasFullContent: Bool,
        hasStructuredBlocks: Bool,
        extractionError: ExtractionError?,
        confidenceReport: ExtractionConfidenceReport?
    ) -> ReaderContentMode {
        guard hasFullContent else {
            if extractionError == .paywall {
                return .previewOnly
            }
            return extractionError == ExtractionError.none || extractionError == nil ? .previewOnly : .degradedFallback
        }

        // Phase 7 — Beta-Round-1 #2: when paywall detection AND chrome
        // leakage signals fire together, the "extracted body" is almost
        // always newsletter signup or cookie-consent text rather than the
        // article. Show only the feed summary instead of plain-text-
        // rendering the chrome.
        if extractionError == .paywall,
           let report = confidenceReport,
           report.metrics.suspiciousPhraseHits >= 2 {
            return .previewOnly
        }

        guard hasStructuredBlocks else {
            return .plainText
        }

        guard let confidenceReport else {
            return .plainText
        }

        switch confidenceReport.tier {
        case .high:
            return .structured
        case .medium, .low:
            return .plainText
        }
    }

    static func shouldAutoRevealFullContent(
        showFullContent: Bool,
        hasAutoPresentedFullContent: Bool,
        fullContent: String?
    ) -> Bool {
        guard !showFullContent else { return false }
        guard !hasAutoPresentedFullContent else { return false }
        guard let fullContent else { return false }
        return !fullContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
