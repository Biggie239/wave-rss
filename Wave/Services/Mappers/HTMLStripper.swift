import Foundation

/// Lightweight regex-based HTML stripping for feed text fields.
nonisolated enum HTMLStripper {
    static func stripHTML(_ html: String) -> String {
        let withoutTags = html.replacingOccurrences(
            of: "<[^>]+>",
            with: "",
            options: .regularExpression
        )
        return decodeHTMLEntities(withoutTags)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Card summary from an RSS description. Some feeds escape the HTML once
    /// more than XML requires (A.V. Club's tags, El HuffPost's whole CDATA
    /// wrapper), so markup only shows up after the first pass. By then a `<`
    /// can also be meant literally (`x < y`, `<Button>`), so that pass only
    /// removes tags real feeds use in text.
    static func feedSummary(_ html: String) -> String {
        let unwrapped = html
            .replacingOccurrences(of: "<![CDATA[", with: "")
            .replacingOccurrences(of: "]]>", with: "")
        return stripHTML(unwrapped)
            .replacingOccurrences(of: textTag, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let textTag = #"</?(?:a|abbr|b|blockquote|br|cite|code|div|em|figcaption|figure|h[1-6]|hr|i|img|li|ol|p|pre|q|s|small|span|strong|sub|sup|u|ul)(?:\s[^<>]*)?/?>"#

    /// Named entity → replacement table. Covers the HTML5 punctuation /
    /// typography set publishers actually ship in feed titles + bodies.
    /// `&amp;` is intentionally last so a doubly-encoded `&amp;hellip;`
    /// resolves to `…` after the first pass turns it into `&hellip;`.
    private static let namedEntityReplacements: [(entity: String, replacement: String)] = [
        ("&nbsp;", " "),
        ("&hellip;", "\u{2026}"),
        ("&mdash;", "\u{2014}"),
        ("&ndash;", "\u{2013}"),
        ("&lsquo;", "\u{2018}"),
        ("&rsquo;", "\u{2019}"),
        ("&ldquo;", "\u{201C}"),
        ("&rdquo;", "\u{201D}"),
        ("&laquo;", "\u{00AB}"),
        ("&raquo;", "\u{00BB}"),
        ("&copy;", "\u{00A9}"),
        ("&reg;", "\u{00AE}"),
        ("&trade;", "\u{2122}"),
        ("&euro;", "\u{20AC}"),
        ("&pound;", "\u{00A3}"),
        ("&yen;", "\u{00A5}"),
        ("&bull;", "\u{2022}"),
        ("&middot;", "\u{00B7}"),
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&quot;", "\""),
        ("&apos;", "'"),
        ("&#39;", "'"),
        ("&amp;", "&")
    ]

    static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        for (entity, replacement) in namedEntityReplacements {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        result = decodeNumericReferences(in: result, pattern: "&#([0-9]+);", radix: 10)
        result = decodeNumericReferences(in: result, pattern: "&#x([0-9a-fA-F]+);", radix: 16)
        return result
    }

    /// Resolves numeric character references like `&#8217;` (decimal) and
    /// `&#x2019;` (hex) to their Unicode code-point characters. Phase-7
    /// fix for Beta-Round-2 #1 — TheVerge titles like "Apple&#8217;s
    /// iPhone revenue" arrived raw because the legacy table only handled
    /// `&#39;`.
    private static func decodeNumericReferences(in text: String, pattern: String, radix: Int) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return text
        }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return text }

        var result = text
        // Replace from the end so each substitution doesn't shift the
        // ranges of unprocessed matches.
        for match in matches.reversed() where match.numberOfRanges > 1 {
            guard let codeRange = Range(match.range(at: 1), in: result),
                  let entireRange = Range(match.range, in: result) else { continue }
            let codeString = String(result[codeRange])
            guard let codePoint = UInt32(codeString, radix: radix),
                  let scalar = Unicode.Scalar(codePoint) else { continue }
            result.replaceSubrange(entireRange, with: String(Character(scalar)))
        }
        return result
    }

    /// Extracts the first article-suitable image URL from an HTML string.
    /// Used as a fallback
    /// when a feed item has no media:* / enclosure image but the
    /// description carries an `<img>` tag.
    ///
    /// Each `<img>` candidate is run through `ImageFiltering.isLikelyArticleImage`
    /// before being accepted, so site-wide chrome (logos, share buttons,
    /// the "bevorzugte Quelle auf Google" promo banner, etc.) is skipped
    /// instead of being mis-picked as the hero image. The OG fallback uses
    /// the same filters, so every image-discovery path applies one rule set.
    static func extractImageURL(from html: String) -> URL? {
        extractAllImageURLs(from: html).first
    }

    /// Every article-suitable image URL in `html`, in document order, with
    /// each candidate passing `ImageFiltering.isLikelyArticleImage`. Used by
    /// the RSSMapper two-pass design to feed the feed-wide boilerplate
    /// frequency detector all of an item's candidates, not just the first.
    ///
    /// `<img src>` is scanned first, then `data-src` (lazy-loaded), then
    /// `srcset` — same precedence as the single-image path. Duplicate URLs
    /// (the same asset reachable via multiple attributes) are de-duplicated
    /// while preserving first-seen order.
    static func extractAllImageURLs(from html: String) -> [URL] {
        let patterns = [
            "<img[^>]+src=[\"']([^\"']+)[\"']",
            "<img[^>]+data-src=[\"']([^\"']+)[\"']",
            "<img[^>]+srcset=[\"']([^\\s,]+)"
        ]

        var seen = Set<String>()
        var urls: [URL] = []
        for pattern in patterns {
            for candidate in filteredCaptureGroups(html: html, pattern: pattern) {
                guard seen.insert(candidate).inserted, let url = URL(string: candidate) else { continue }
                urls.append(url)
            }
        }
        return urls
    }

    /// Every capture group for `pattern`, in document order, that survives
    /// `ImageFiltering.isLikelyArticleImage`. The earlier single-result
    /// implementation took the very first match unconditionally and then
    /// rejected it with a tiny inline `["1x1","tracking","pixel"]` allow-
    /// list — which falsely picked promo banners as hero images.
    private static func filteredCaptureGroups(html: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return []
        }
        let range = NSRange(html.startIndex..., in: html)
        var results: [String] = []
        for match in regex.matches(in: html, options: [], range: range) {
            guard match.numberOfRanges > 1,
                  let captureRange = Range(match.range(at: 1), in: html) else { continue }
            let candidate = String(html[captureRange])
            if ImageFiltering.isLikelyArticleImage(candidate) {
                results.append(candidate)
            }
        }
        return results
    }
}
