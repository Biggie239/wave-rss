import Foundation

/// Minimal seam used by `ArticleFullTextService` so tests can inject a
/// fake fetcher without spinning up real networking. Only the single
/// method that the service calls is included; everything else on
/// `HTMLFetcher` remains concrete.
protocol HTMLFetching: Sendable {
    func fetch(_ url: URL, timeout: TimeInterval) async throws -> (html: String, finalURL: URL)
}

/// Reliable HTML fetcher for article-body extraction. Replaces the bare
/// `URLSession.shared.data(from:)` call in `FeedManager.extractFullContent`
/// with a Mobile-Safari User-Agent (some publishers 403 the default
/// `URLSession` UA), tracking-parameter scrubbing, charset-aware decoding,
/// and an explicit timeout that fails fast on dead servers.
///
/// Scope is intentionally narrow: only the article-body fetch routes
/// through here. Feed-XML fetches in `FeedManager.addFeed` /
/// `refreshFeed` keep `URLSession.shared.data(from:)` because feeds are
/// less Bot-suspect and we don't want to risk a regression on the
/// production sync path during Phase 3.
nonisolated struct HTMLFetcher: HTMLFetching {

    // MARK: - Tunables

    /// Matches `OGImageFetcher`'s UA so server-side bot fingerprints stay
    /// consistent across both fetch paths the app makes per article.
    nonisolated static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    /// `nonisolated` so it's usable as a default-argument expression from
    /// non-main-actor contexts — default values are evaluated at the call
    /// site and the module's default-MainActor isolation would otherwise
    /// reject the reference there.
    nonisolated static let defaultTimeout: TimeInterval = 15

    /// Tracking / attribution query parameters that publishers append to
    /// shared URLs. Stripping them avoids saving fingerprintable URLs to
    /// the article cache and protects the user from unwittingly re-sending
    /// the marketing-source attribution back to the publisher on each
    /// re-fetch.
    static let trackingParams: Set<String> = [
        // Google / Urchin
        "utm_source", "utm_medium", "utm_campaign", "utm_content", "utm_term",
        "utm_id", "utm_name", "utm_cid", "utm_reader",
        // Click identifiers
        "fbclid", "gclid", "msclkid", "yclid", "dclid", "twclid",
        // Mailchimp / HubSpot / SendGrid
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "hsCtaTracking",
        // Google Analytics linker
        "_ga", "_gl",
        // Instagram / Vero
        "igshid", "vero_conv", "vero_id",
        // Common ref attributions
        "ref", "ref_src", "ref_url", "referrer",
        // Webtrekk
        "wt_mc", "wt_zmc"
    ]

    // MARK: - State

    private let session: URLSession

    init(session: URLSession = HTTPSEnforcingURLSession.shared) {
        self.session = session
    }

    // MARK: - Entry Point

    /// Fetches the URL and returns the decoded HTML plus the final URL
    /// after redirect resolution. Throws `HTMLFetchError.unsupportedScheme`
    /// or `missingHost` before any network I/O; throws
    /// `HTMLFetchError.decodingFailed` when the response body can't be
    /// coerced into a String under any of the candidate encodings.
    func fetch(_ url: URL, timeout: TimeInterval = HTMLFetcher.defaultTimeout) async throws -> (html: String, finalURL: URL) {
        let fetchURL = try Self.prepareFetchURL(url)
        let cleanURL = Self.stripTrackingParams(from: fetchURL)
        var request = URLRequest(url: cleanURL, timeoutInterval: timeout)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("de-DE,de;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: request)
        let finalURL = response.url ?? cleanURL

        guard let html = Self.decodeHTML(data, response: response) else {
            throw HTMLFetchError.decodingFailed
        }
        return (html, finalURL)
    }

    // MARK: - URL hygiene

    /// Accepts `https` as-is, upgrades `http` → `https`, and rejects every
    /// other scheme (`javascript:`, `file:`, `data:`, …) before any
    /// network request. ATS does not cover non-HTTP schemes; a feed item
    /// URL must not be able to trigger those loads.
    static func prepareFetchURL(_ url: URL) throws -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw HTMLFetchError.malformedURL
        }

        let scheme = (components.scheme ?? "").lowercased()
        switch scheme {
        case "http":
            components.scheme = "https"
        case "https":
            break
        case "":
            throw HTMLFetchError.malformedURL
        default:
            throw HTMLFetchError.unsupportedScheme(scheme)
        }

        guard let host = components.host, !host.isEmpty else {
            throw HTMLFetchError.missingHost
        }
        guard let prepared = components.url else {
            throw HTMLFetchError.malformedURL
        }
        return prepared
    }

    static func stripTrackingParams(from url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems, !items.isEmpty else {
            return url
        }
        let cleaned = items.filter { !trackingParams.contains($0.name) }
        components.queryItems = cleaned.isEmpty ? nil : cleaned
        return components.url ?? url
    }

    // MARK: - Charset-aware decoding

    static func decodeHTML(_ data: Data, response: URLResponse) -> String? {
        let encoding = inferEncoding(from: response, data: data)
        if let html = String(data: data, encoding: encoding) {
            return html
        }
        // Fall back to UTF-8 if the inferred encoding doesn't decode (some
        // publishers misdeclare their charset) — and finally to ISO Latin 1
        // which always decodes any byte sequence.
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
    }

    static func inferEncoding(from response: URLResponse, data: Data) -> String.Encoding {
        if let httpResponse = response as? HTTPURLResponse,
           let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type"),
           let charset = parseCharset(in: contentType),
           let encoding = ianaCharsetToEncoding(charset) {
            return encoding
        }
        if let prefix = String(data: data.prefix(1024), encoding: .ascii),
           let charset = parseMetaCharset(in: prefix),
           let encoding = ianaCharsetToEncoding(charset) {
            return encoding
        }
        return .utf8
    }

    /// Extracts `charset=...` from a `Content-Type` header value, e.g.
    /// `"text/html; charset=utf-8"` → `"utf-8"`.
    static func parseCharset(in contentType: String) -> String? {
        let pattern = "charset\\s*=\\s*[\"']?([^;\"'\\s]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: contentType, range: NSRange(contentType.startIndex..., in: contentType)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: contentType) else {
            return nil
        }
        return String(contentType[range])
    }

    /// Extracts charset from `<meta charset="…">` or
    /// `<meta http-equiv="Content-Type" content="…; charset=…">`.
    static func parseMetaCharset(in html: String) -> String? {
        let pattern = "<meta[^>]+charset\\s*=\\s*[\"']?([^\"'>\\s/]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return String(html[range])
    }

    static func ianaCharsetToEncoding(_ charset: String) -> String.Encoding? {
        switch charset.lowercased() {
        case "utf-8", "utf8":               return .utf8
        case "iso-8859-1", "latin1", "latin-1": return .isoLatin1
        case "iso-8859-2", "latin2":        return .isoLatin2
        case "windows-1252", "cp1252":      return .windowsCP1252
        case "windows-1250", "cp1250":      return .windowsCP1250
        case "windows-1251", "cp1251":      return .windowsCP1251
        case "ascii", "us-ascii":           return .ascii
        case "shift_jis", "shift-jis", "sjis": return .shiftJIS
        case "euc-jp":                      return .japaneseEUC
        case "iso-2022-jp":                 return .iso2022JP
        case "utf-16":                      return .utf16
        case "utf-16le":                    return .utf16LittleEndian
        case "utf-16be":                    return .utf16BigEndian
        default:                            return nil
        }
    }
}

enum HTMLFetchError: Error, Equatable {
    case decodingFailed
    case unsupportedScheme(String)
    case malformedURL
    case missingHost
}
