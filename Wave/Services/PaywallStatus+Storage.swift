import Foundation

/// Bridge between the in-memory `PaywallStatus` sum type and SwiftData's
/// primitive-only storage on `Article`. Two-field layout
/// (`paywallStatusKind` + `paywallReasonRaw`) keeps the data queryable
/// directly via `#Predicate` without Codable serialisation overhead.
extension PaywallStatus {

    /// Stable string identifier for the storage column. Matches the case
    /// names exactly so a future maintainer can grep `git log` and find every
    /// touchpoint in one search.
    var storageKind: String {
        switch self {
        case .free: return "free"
        case .soft: return "soft"
        case .hard: return "hard"
        }
    }

    /// Reconstructs a `PaywallStatus` from the two stored columns. Defaults
    /// to `.free` when kind is nil/unknown so legacy articles ingested
    /// before Phase 4b2 (where the columns weren't populated) get the
    /// "no banner" treatment instead of a misclassification.
    ///
    /// When the kind is `.soft`/`.hard` but the reason is missing or
    /// unparseable, falls back to a generic reason for the kind so the
    /// reader still gets a banner — better to show "you might be paywalled"
    /// than to silently treat a known-soft article as free.
    static func from(kind: String?, reasonRaw: String?) -> PaywallStatus {
        guard let kind = kind?.lowercased() else { return .free }
        let reason = reasonRaw.flatMap(PaywallReason.init(rawValue:))
        switch kind {
        case "soft":
            return .soft(reason: reason ?? .domainAllowlistMetered)
        case "hard":
            return .hard(reason: reason ?? .genericPaywallSelector)
        default:
            return .free
        }
    }
}
