import Foundation
import SwiftSoup

/// Pure text-normalization helpers extracted from `ArticleExtractor`
/// — Phase 1 of the audit's recommended ArticleExtractor split
/// ("DOM cleanup, candidate scoring, block conversion, quality
/// validation"). This namespace owns the post-extraction text
/// hygiene: HTML entity decoding, whitespace collapse, navigation-
/// bullet filtering, and reading-time calculation.
///
/// All functions are `nonisolated static` and pure — same input
/// → same output, no shared state, callable from any actor. The
/// extraction pipeline routes through these from its post-strategy
/// finalisation steps; views call `decodeHTMLEntities` directly
/// (preserved as a static-forwarding wrapper on `ArticleExtractor`
/// for back-compat with existing call sites).
enum ArticleTextNormalizer {

    // MARK: - HTML entity decoding

    /// Decode HTML entities (numeric and named) by routing through
    /// SwiftSoup. Wraps the input in `<p>...</p>` so leading/trailing
    /// whitespace survives the parser, then reads `.text()` back.
    /// Returns the input unchanged on parse failure rather than
    /// nil — callers don't need an error path for this kind of
    /// best-effort cleanup.
    nonisolated static func decodeHTMLEntities(_ text: String) -> String {
        guard let parsed = try? SwiftSoup.parse("<p>\(text)</p>"),
              let decoded = try? parsed.text() else {
            return text
        }
        return decoded
    }

    // MARK: - Reading time

    /// Estimate reading time in minutes at 200 WPM, floored at 1.
    /// Whitespace + newline split, empty tokens dropped. Pure math.
    nonisolated static func calculateReadingTime(_ text: String) -> Int {
        let words = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        let wordsPerMinute = 200
        return max(1, words.count / wordsPerMinute)
    }

    // MARK: - Whitespace normalisation

    /// Tidy up extraction output:
    /// - Normalise CRLF / CR → LF
    /// - Collapse runs of `[space tab]+` to a single space
    /// - Trim leading/trailing whitespace from each line
    /// - Cap consecutive blank lines at 2 (one paragraph gap)
    /// - Strip leading whitespace before punctuation, ensure a
    ///   single space after `,;:!?` when followed by a letter, and after
    ///   a sentence-ending period (lowercase word, then uppercase letter)
    nonisolated static func normalizeWhitespace(_ text: String) -> String {
        var content = text

        content = content.replacingOccurrences(of: "\r\n", with: "\n")
        content = content.replacingOccurrences(of: "\r", with: "\n")

        content = content.replacingOccurrences(
            of: "[ \\t]+",
            with: " ",
            options: .regularExpression
        )

        content = content.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")

        content = content.replacingOccurrences(
            of: "\n{3,}",
            with: "\n\n",
            options: .regularExpression
        )

        content = content.replacingOccurrences(
            of: " +([.,;:!?])",
            with: "$1",
            options: .regularExpression
        )

        content = content.replacingOccurrences(
            of: "([,;:!?])([A-Za-z])",
            with: "$1 $2",
            options: .regularExpression
        )

        content = spacingGluedSentences(in: content)

        return content
    }

    // MARK: - Glued sentences

    /// Word endings after a period that mark a domain or file name rather
    /// than the start of a new sentence ("Example.Com", "Node.Js").
    private nonisolated static let domainLikeSuffixes: Set<String> = [
        "com", "org", "net", "gov", "edu", "info", "app", "dev", "io", "co",
        "de", "at", "ch", "eu", "uk", "us", "fr", "js", "ts", "html", "pdf",
    ]

    /// Inserts the missing space between two sentences that extraction glued
    /// together ("frei.Über" → "frei. Über"). A period is only treated as a
    /// sentence end when a lowercase word precedes it and an uppercase letter
    /// follows; mail addresses, URLs and domain-like tokens stay untouched
    /// (B-050: spacing every period broke "a.m.", "nasa.gov" and "z.B.").
    ///
    /// Known limit: "word.Word" is ambiguous by shape. A bare domain written
    /// with a capitalised ending outside `domainLikeSuffixes` ("Example.Cloud")
    /// still gets a space. Glued sentences are far more common in extracted
    /// text than such domains, so the repair stays on for the ambiguous case.
    nonisolated static func spacingGluedSentences(in text: String) -> String {
        // Swift Regex has no lookbehind, so the two lowercase letters are matched.
        let candidate = /[a-zäöüß]{2}\.(?=[A-ZÄÖÜ])/
        var result = ""
        var cursor = text.startIndex
        for match in text.matches(of: candidate) {
            let afterPeriod = match.range.upperBound
            let period = text.index(before: afterPeriod)
            result += text[cursor..<afterPeriod]
            if !isInsideProtectedToken(text, period: period, afterPeriod: afterPeriod) {
                result += " "
            }
            cursor = afterPeriod
        }
        result += text[cursor...]
        return result
    }

    private nonisolated static func isInsideProtectedToken(
        _ text: String,
        period: String.Index,
        afterPeriod: String.Index
    ) -> Bool {
        let nextWord = text[afterPeriod...].prefix { $0.isLetter }
        if domainLikeSuffixes.contains(nextWord.lowercased()) { return true }

        let tokenStart = text[..<period].lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        let tokenEnd = text[afterPeriod...].firstIndex(where: \.isWhitespace) ?? text.endIndex
        let token = text[tokenStart..<tokenEnd].lowercased()
        return token.contains("@") || token.contains("://") || token.hasPrefix("www.")
    }

    // MARK: - Navigation-bullet filtering

    /// Drops bullet items and metadata lines that look like site
    /// chrome rather than article content. Heuristic — operates
    /// line-by-line on plain text. Examples removed:
    /// - Bullet lines whose content matches a known nav keyword
    ///   (`Home`, `Subscribe`, `Share`, German `Link kopieren`, …)
    /// - Section labels (`Most Popular`, `Trending`, `Newsletter`)
    /// - Author/date metadata signatures (`Emma RothJan 26`,
    ///   `Image: The Verge`, `2 hours ago`)
    /// - Form chrome (`Email (required)`, `Sign up`, …)
    nonisolated static func filterNavigationBullets(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        let filteredLines = lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lowercased = trimmed.lowercased()

            // Skip empty lines
            if trimmed.isEmpty { return true }

            // Skip metadata lines
            for pattern in metadataPatterns {
                if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                   regex.firstMatch(in: lowercased, range: NSRange(lowercased.startIndex..., in: lowercased)) != nil {
                    return false
                }
            }

            // Skip lines that are just "Part Of" or similar
            if lowercased == "part of" || lowercased == "see all updates" || lowercased == "see all" {
                return false
            }

            // Skip lines that look like author bylines with dates ("Emma RothJan 26")
            if let regex = try? NSRegularExpression(pattern: "[A-Z][a-z]+\\s+[A-Z][a-z]+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)"),
               regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil {
                return false
            }

            // Bullet lines: keep if not a nav keyword
            guard trimmed.hasPrefix("\u{2022}") else {
                return true
            }

            let bulletText = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
            let bulletLowercased = bulletText.lowercased()

            if navigationKeywords.contains(bulletLowercased) {
                return false
            }

            // Short single-word bullets that prefix/suffix-match a nav keyword
            if bulletText.count < 20 && !bulletText.contains(" ") {
                if navigationKeywords.contains(where: { bulletLowercased.hasPrefix($0) || bulletLowercased.hasSuffix($0) }) {
                    return false
                }
            }

            // Very short bullet items (< 5 chars) — almost always nav
            if bulletText.count < 5 {
                return false
            }

            return true
        }

        return filteredLines.joined(separator: "\n")
    }

    // MARK: - Keyword + pattern lists (file-private)

    /// Bullet-text values that mark a line as site chrome rather
    /// than article content. Lowercased for case-insensitive match.
    /// Mix of English and German because the catalog spans both.
    nonisolated private static let navigationKeywords: Set<String> = [
        "home", "tech", "features", "gadgets", "link", "share", "gift",
        "about", "contact", "menu", "search", "subscribe", "login",
        "sign in", "sign up", "register", "newsletter", "more",
        "news", "sports", "entertainment", "culture", "science",
        "business", "politics", "opinion", "video", "podcasts",
        "follow", "like", "tweet", "facebook", "twitter", "x", "instagram",
        "youtube", "tiktok", "reddit", "email", "print", "save",
        "comments", "reply", "copy", "copy link", "bookmark", "read more",
        "x.com", "e-mail", "mail", "messenger",
        // Additional social share targets seen on TechRadar/Engadget/etc.
        "pinterest", "flipboard", "threads", "whatsapp", "telegram",
        "linkedin", "tumblr", "bluesky", "mastodon",
        "trending", "popular", "latest", "top stories", "editors picks",
        // Additional navigation keywords from The Verge
        "report", "policy", "reviews", "guides", "deals", "how-to",
        "creator", "creators", "gaming", "ai", "apple", "google",
        "microsoft", "amazon", "meta", "samsung", "crypto", "nft",
        "climate", "space", "health", "transportation", "security",
        "apps", "web", "social", "streaming", "movies", "tv", "music",
        "part of", "see all", "see all updates", "related", "also read",
        "advertise", "privacy", "terms", "cookie", "accessibility",
        // Newsletter/signup related
        "register now", "subscribe now", "join now", "join free",
        "email (required)", "email address", "your email", "enter email",
        // Popular/trending sections
        "most popular", "most read", "top stories", "trending now",
        "more of", "read next", "up next", "you may also like",
        "recommended for you", "popular now", "editors' picks",
        "what to read next", "don't miss", "you might like",
        // Legal/form text
        "by submitting", "terms and privacy", "privacy notice",
        "advertiser content", "sponsored content", "advertisement",
        "privacy policy", "terms of service", "terms of use",
        // Additional navigation
        "all stories", "view all", "load more", "show more",
        "previous", "next", "back to top", "go to top",
        "link kopieren", "weitere optionen zum teilen",
        "zur merkliste hinzufügen", "zur merkliste hinzufuegen",
        "artikel anhören", "artikel anhoeren"
    ]

    /// Regex patterns identifying metadata / chrome lines that
    /// should be removed regardless of bullet status.
    nonisolated private static let metadataPatterns: [String] = [
        "^image:\\s*",
        "^photo\\s*(by|credit|courtesy)",
        "^illustration\\s*(by)?",
        "^(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\\s*\\d",
        "\\d{1,2}\\s*(hours?|mins?|days?)\\s*ago$",
        "^part of$",
        "^see all",
        "^follow\\s",
        "^subscribe\\s",
        // Section headings to filter
        "^most popular$",
        "^most read$",
        "^trending$",
        "^trending now$",
        "^sign up$",
        "^register$",
        "^register now$",
        "^email \\(required\\)$",
        "^email address$",
        "^your email$",
        "^enter email$",
        // Legal/form text patterns
        "^by submitting",
        "^advertiser content",
        "^sponsored",
        "^advertisement$",
        // Newsletter sections
        "^newsletter$",
        "^get the",
        "^sign up for",
        "^subscribe to",
        "^join our",
        // Related content headers
        "^recommended$",
        "^you may also like$",
        "^read next$",
        "^up next$",
        "^more from$",
        "^more of$",
        // Newsletter signup confirmation chrome (TechRadar etc.)
        "^you are now subscribed",
        "^your newsletter sign-?up was successful",
        "^thank you for subscribing",
        "^join the club$",
        "^sign up for breaking news",
        "^breaking news, reviews, opinion",
        // Pure social-share bullets
        "^copy link$",
        "^share this",
        "^share on ",
        "^jump to",
        "^zur merkliste",
        "^artikel anho",
        "^weitere optionen zum teilen$"
    ]
}
