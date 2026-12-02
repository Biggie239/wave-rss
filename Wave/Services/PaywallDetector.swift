import Foundation

/// Multi-signal paywall detector. Replaces the legacy 13-keyword
/// `ArticleExtractor.detectPaywall` with seven classification layers
/// applied in priority order. Returns a `PaywallStatus` so the
/// presentation layer can pick the right UI per state instead of a
/// binary block.
///
/// Detection only — never bypass. Hard-paywalled articles surface a
/// "open in Safari" CTA via the existing `previewOnly` reader mode.
nonisolated struct PaywallDetector {

    private let domainAllowlist: PaywallDomainAllowlist

    init(domainAllowlist: PaywallDomainAllowlist = .bundled) {
        self.domainAllowlist = domainAllowlist
    }

    // MARK: - Entry Point

    /// Inspects the article HTML, the source URL host, and optional
    /// feed-side context (the same `contentEncoded` / `summary` the feed
    /// shipped) and returns the best-matching `PaywallStatus`.
    ///
    /// - Parameters:
    ///   - html: extracted article HTML or the source page HTML.
    ///   - sourceURL: optional final URL after redirects — used for the
    ///     domain allowlist layer.
    ///   - feedContentEncoded: feed item's `<content:encoded>` (post B.2).
    ///   - feedSummary: feed item's `<description>` / Atom `<summary>`.
    func detect(
        in html: String,
        sourceURL: URL? = nil,
        feedContentEncoded: String? = nil,
        feedSummary: String? = nil
    ) -> PaywallStatus {
        // Strong-signal layers — each independently sufficient to call
        // .hard. Schema.org structured data, vendor-specific paywall
        // widget DOM, and explicit meta tags all encode publisher
        // intent unambiguously.
        if jsonLDDeclaresPaywall(in: html) {
            return .hard(reason: .jsonLDIsAccessibleForFree)
        }

        if let domSelectorReason = matchedDOMSelectorReason(in: html) {
            return .hard(reason: domSelectorReason)
        }

        if metaDeclaresLocked(in: html) {
            return .hard(reason: .metaContentTier)
        }

        if let host = sourceURL?.host?.lowercased() {
            if domainAllowlist.isHard(host) {
                return .hard(reason: .domainAllowlistHard)
            }
            if domainAllowlist.isMetered(host) {
                return .soft(reason: .domainAllowlistMetered)
            }
        }

        // Soft-signal layers — Phase 7b downgraded phrase-match from hard
        // to soft because legitimate analytical articles that DISCUSS
        // paywalls / subscription mechanics were getting blocked. Soft
        // surfaces a dismissable banner instead of routing to previewOnly,
        // so a false-positive on a free article still lets the reader
        // see the body.
        if matchedPaywallPhrase(in: html) {
            return .soft(reason: .phraseMatch)
        }

        if rssLooksLikeTeaser(content: feedContentEncoded, summary: feedSummary) {
            return .soft(reason: .rssTeaser)
        }

        if lengthHeuristicTriggered(in: html) {
            return .soft(reason: .lengthHeuristic)
        }

        return .free
    }

    // MARK: - Layer 1 — JSON-LD

    /// Looks for `"isAccessibleForFree": false` inside any
    /// `<script type="application/ld+json">` block. Schema.org's
    /// NewsArticle spec sets the contract; Google's structured-data
    /// guidelines mandate it for paywalled content as a search-ranking
    /// signal — so most major publishers ship it correctly.
    private func jsonLDDeclaresPaywall(in html: String) -> Bool {
        let pattern = #"<script[^>]+type=["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return false
        }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        for match in matches where match.numberOfRanges > 1 {
            let payload = nsHTML.substring(with: match.range(at: 1))
            // Tolerate whitespace around the colon and capitalisation
            // variants ("False" / "FALSE" / "false").
            let normalized = payload.replacingOccurrences(of: " ", with: "").lowercased()
            if normalized.contains(#""isaccessibleforfree":false"#) {
                return true
            }
        }
        return false
    }

    // MARK: - Layer 2 — DOM selectors

    /// Looks for known paywall-widget container class/attribute markers.
    /// Maps each match to the most specific `PaywallReason` so telemetry
    /// can attribute correctly.
    private func matchedDOMSelectorReason(in html: String) -> PaywallReason? {
        let lowered = html.lowercased()
        // Piano / Tinypass dominates US digital subscriptions.
        if lowered.contains("class=\"tp-modal") || lowered.contains("class='tp-modal")
            || lowered.contains("tp-backdrop") {
            return .piano
        }
        if lowered.contains("zephr-regwall") || lowered.contains("class=\"zephr-")
            || lowered.contains("class='zephr-") {
            return .zephr
        }
        if lowered.contains("class=\"paywall") || lowered.contains("class='paywall")
            || lowered.contains("data-paywall")
            || lowered.contains("class=\"lp-modal") || lowered.contains("class='lp-modal") {
            return .genericPaywallSelector
        }
        return nil
    }

    // MARK: - Layer 3 — Phrase regex

    /// Only matches when the phrase appears in the last 25% of the
    /// stripped body — paywall CTAs land at the truncation point, not
    /// inline in the middle of an article. Stops false-positives where
    /// an article *about* paywalls quotes the phrase.
    private func matchedPaywallPhrase(in html: String) -> Bool {
        let plainText = HTMLStripper.stripHTML(html)
        guard !plainText.isEmpty else { return false }
        let cutoff = max(0, plainText.count - max(plainText.count / 4, 400))
        let tail = plainText.suffix(plainText.count - cutoff).lowercased()

        let patterns: [String] = [
            #"subscribe (now )?to (continue|keep reading)"#,
            #"this (article|post) is for (paid |paying )?subscribers"#,
            #"you('|')?ve reached your (article|free) limit"#,
            #"create a free account to (keep reading|continue)"#,
            #"to read this (article|story), please (sign in|subscribe)"#,
            // German publishers (SPIEGEL+, ZEIT+, NZZ, FAZ Plus)
            #"abonnieren sie"#,
            #"zum weiterlesen anmelden"#,
            #"plus[- ]artikel"#,
            #"jetzt (\\d+ )?wochen kostenlos lesen"#,
            #"weiterlesen mit (spiegel\\+|zeit\\+|nzz\\+|faz\\+|sz\\+)"#
        ]

        for pattern in patterns {
            if tail.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    // MARK: - Layer 4 — Length heuristic

    /// If Schema.org `wordCount` is declared and the actual body is < 30%
    /// of it, the page is rendering a teaser. Soft signal because some
    /// sites declare `wordCount` for the whole article incl. comments
    /// while the body itself is shorter — false-positive rate too high
    /// to call it `.hard`.
    private func lengthHeuristicTriggered(in html: String) -> Bool {
        guard let declaredCount = extractSchemaWordCount(from: html), declaredCount >= 400 else {
            return false
        }
        let plainText = HTMLStripper.stripHTML(html)
        let bodyWords = plainText
            .split { $0.isWhitespace || $0.isNewline }
            .count
        return Double(bodyWords) < Double(declaredCount) * 0.30
    }

    private func extractSchemaWordCount(from html: String) -> Int? {
        // Pattern matches both bare "wordCount":1234 and quoted "1234".
        let pattern = #""wordCount"\s*:\s*"?(\d{1,7})"?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return Int(html[range])
    }

    // MARK: - Layer 5 — Meta tags

    private func metaDeclaresLocked(in html: String) -> Bool {
        let patterns = [
            #"<meta[^>]+name=["']article:content_tier["'][^>]+content=["']locked["']"#,
            #"<meta[^>]+content=["']locked["'][^>]+name=["']article:content_tier["']"#,
            #"<meta[^>]+name=["']DCSext\.contentaccess["'][^>]+content=["']paid["']"#,
            #"<meta[^>]+content=["']paid["'][^>]+name=["']DCSext\.contentaccess["']"#
        ]
        for pattern in patterns {
            if html.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    // MARK: - Layer 7 — RSS teaser shape

    /// True when the feed item's `contentEncoded` is byte-identical to the
    /// `summary` and both are short — classic teaser feed where the
    /// publisher repeats the same blurb in both fields and gates the body
    /// behind the website.
    private func rssLooksLikeTeaser(content: String?, summary: String?) -> Bool {
        guard let content = content?.trimmingCharacters(in: .whitespacesAndNewlines),
              let summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty, !summary.isEmpty else {
            return false
        }
        guard content.count < 500, summary.count < 500 else { return false }
        // Compare against stripped-HTML versions so markup differences don't
        // cause false-negatives ("<p>X</p>" vs "X").
        return HTMLStripper.stripHTML(content) == HTMLStripper.stripHTML(summary)
    }
}

// MARK: - Domain allowlist

/// Bundled paywall-domain classification, decoded from
/// `Wave/Resources/paywall-domains.json` at first access.
nonisolated struct PaywallDomainAllowlist: Codable, Sendable, Equatable {
    let hard: [String]
    let metered: [String]
    let sometimes: [String]

    static let bundled: PaywallDomainAllowlist = {
        guard let url = Bundle.main.url(forResource: "paywall-domains", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PaywallDomainAllowlist.self, from: data) else {
            // Empty allowlist still works — other detection layers carry
            // the load. Logged via the AppLogger.feed channel from
            // ArticleExtractor's first invocation if needed.
            return PaywallDomainAllowlist(hard: [], metered: [], sometimes: [])
        }
        return decoded
    }()

    func isHard(_ host: String) -> Bool {
        hard.contains { matches(host: host, domain: $0) }
    }

    func isMetered(_ host: String) -> Bool {
        metered.contains { matches(host: host, domain: $0) }
    }

    func isSometimes(_ host: String) -> Bool {
        sometimes.contains { matches(host: host, domain: $0) }
    }

    /// Subdomain-aware match: `"www.nytimes.com"` → `"nytimes.com"`.
    private func matches(host: String, domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }
}
