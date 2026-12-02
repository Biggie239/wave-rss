import Foundation

/// Single source of truth for "is this string a feed URL we'll accept?"
/// validation. Was previously duplicated and inconsistent: the manual
/// `AddFeedView` path was just `URL(string:)`, while `FeedImportRouter`
/// imposed scheme + host requirements. Closes audit Security finding
/// "Feed URL Input validiert manuell keine erlaubten Schemes".
///
/// Rules (per audit):
/// - Only `http`, `https`, `feed` schemes accepted.
/// - Host is required (rejects `https://`, `https:///path`, etc).
/// - `http` → `https` is auto-upgraded; `feed://` → `https://`.
/// - URL string is trimmed of whitespace before parsing.
nonisolated enum FeedURLValidator {

    enum ValidationError: LocalizedError, Equatable {
        case empty
        case malformed
        case unsupportedScheme(String)
        case missingHost

        var errorDescription: String? {
            switch self {
            case .empty:
                return String(localized: "Bitte gib eine URL ein.")
            case .malformed:
                return String(localized: "Ungültige URL")
            case .unsupportedScheme(let scheme):
                return String(localized: "Schema „\(scheme)“ wird nicht unterstützt. Verwende http, https oder feed.")
            case .missingHost:
                return String(localized: "Die URL braucht einen Host (z. B. example.com).")
            }
        }
    }

    /// Returns a normalized HTTPS URL ready to feed into
    /// `FeedManager.addFeed`. Throws a typed `ValidationError` so
    /// callers can surface a precise message to the user instead of
    /// the generic "Ungültige URL" the manual path used to emit.
    static func normalize(_ rawInput: String) throws -> URL {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ValidationError.empty }

        guard let url = URL(string: trimmed),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw ValidationError.malformed
        }

        let scheme = (components.scheme ?? "").lowercased()
        switch scheme {
        case "http", "feed":
            // Auto-upgrade to https. ATS-hardening means we never emit
            // plain-HTTP traffic from the feed-fetch path anyway, so
            // surfacing http to the user is misleading — the request
            // would be rewritten by `HTTPSEnforcingURLSession` on the
            // wire regardless.
            components.scheme = "https"
        case "https":
            break
        case "":
            throw ValidationError.malformed
        default:
            throw ValidationError.unsupportedScheme(scheme)
        }

        guard let host = components.host, !host.isEmpty else {
            throw ValidationError.missingHost
        }

        guard let normalized = components.url else {
            throw ValidationError.malformed
        }
        return normalized
    }
}
