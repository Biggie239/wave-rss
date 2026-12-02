import Foundation

/// Granular paywall classification surfaced by `PaywallDetector`. Lets the
/// presentation layer pick the right UI per state — "blocked, here's the
/// teaser" for `.hard`, "you're seeing the available portion" for
/// `.soft`, no banner at all for `.free`.
///
/// `ExtractionError.paywall` is the legacy binary signal kept for
/// backward compatibility with `Article.extractionError`. It still gets
/// set on `.hard` so existing call sites (FeedManager, ReaderView's
/// previewOnly branch) keep working unchanged.
nonisolated enum PaywallStatus: Equatable, Sendable {
    case free
    case soft(reason: PaywallReason)
    case hard(reason: PaywallReason)

    var isPaywalled: Bool {
        switch self {
        case .free: return false
        case .soft, .hard: return true
        }
    }

    var isHard: Bool {
        if case .hard = self { return true }
        return false
    }

    var reason: PaywallReason? {
        switch self {
        case .free: return nil
        case .soft(let reason), .hard(let reason): return reason
        }
    }
}

/// The signal that triggered the classification. Useful for telemetry,
/// the debug overlay, and tuning the heuristic when a publisher's
/// markup changes.
enum PaywallReason: String, Codable, Sendable, Equatable {
    /// `<script type="application/ld+json">` declares
    /// `isAccessibleForFree: false` per Schema.org's NewsArticle spec.
    case jsonLDIsAccessibleForFree

    /// Piano / Tinypass widget container (`.tp-modal`, `.tp-backdrop`).
    case piano

    /// Zephr regwall container.
    case zephr

    /// Generic paywall selector (`.paywall`, `[data-paywall]`, `.lp-modal`).
    case genericPaywallSelector

    /// Body text matched a "subscribe to keep reading" / German
    /// equivalent phrase.
    case phraseMatch

    /// Extracted word count is < 30% of the publisher-declared
    /// Schema.org `wordCount` — the page renders a teaser, not the body.
    case lengthHeuristic

    /// `<meta name="article:content_tier" content="locked">` or
    /// `<meta name="DCSext.contentaccess" content="paid">` declared.
    case metaContentTier

    /// Source URL host is on the bundled hard-paywall allowlist.
    case domainAllowlistHard

    /// Source URL host is on the bundled metered-paywall allowlist.
    case domainAllowlistMetered

    /// Feed item's `contentEncoded` and `summary` are byte-identical and
    /// both shorter than 500 chars — classic teaser-only RSS shape.
    case rssTeaser
}
