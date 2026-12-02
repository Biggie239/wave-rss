import Foundation

/// Shared promo / chrome image filter used by both the RSS description-image
/// fallback and the Open Graph "first content image" fallback.
///
/// Both paths historically picked the first `<img>` they saw, which is often a
/// site-wide promo banner (Caschy's Blog repeatedly served the same "Als
/// bevorzugte Quelle auf Google" graphic), a 1×1 tracking pixel, or a share
/// button. Centralising the rejection list keeps RSS and OG behaviour aligned.
nonisolated enum ImageFiltering {
    /// Returns `true` when the URL string looks like real article artwork —
    /// i.e. it does not match any deny pattern from `Constants.Images`.
    ///
    /// The deny list already covers the dominant tracking-GIF filename
    /// patterns (`1x1`, `pixel`, `tracking`, `spacer`, `blank`, …), so
    /// a real article-hero GIF — animated explainers, recipe loops,
    /// product previews — passes through. The previous unconditional
    /// `.gif` reject dropped these too and left cards thumbnailless on
    /// publishers that legitimately use GIF assets (Codex P2 round 3,
    /// PR #7).
    static func isLikelyArticleImage(_ url: String) -> Bool {
        let lower = url.lowercased()
        for pattern in Constants.Images.promoImageDenyPatterns where lower.contains(pattern) {
            return false
        }
        if isChromeLogo(lower) { return false }
        return true
    }

    /// Rejects only *true* site-chrome logos. `"logo"` cannot be a bare deny
    /// substring because tech-news heroes are frequently about logos
    /// (`gemini-omni-logo-1024x576.jpg`). Real WordPress content images carry a
    /// dimension suffix (`-1024x576`), so their stem never ends in `-logo`;
    /// only header/site logos like `logo.svg` or `site-logo.png` match here.
    private static func isChromeLogo(_ lowercasedURL: String) -> Bool {
        // Check the path's filename stem AND any image-proxy identity value
        // carried in the query: for proxy/CDN URLs the real filename lives in
        // the query (e.g. `?url=site-logo.png`), not the path, so inspecting
        // only the path would let a proxied site logo slip through.
        let withoutFragment = lowercasedURL.split(
            separator: "#", maxSplits: 1, omittingEmptySubsequences: false
        ).first.map(String.init) ?? lowercasedURL
        let querySplit = withoutFragment.split(
            separator: "?", maxSplits: 1, omittingEmptySubsequences: false
        ).map(String.init)

        var stems = [filenameStem(of: querySplit[0])]
        if querySplit.count > 1 {
            for pair in querySplit[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                guard kv.count == 2, identityProxyQueryKeys.contains(kv[0]) else { continue }
                let value = kv[1].removingPercentEncoding ?? kv[1]
                stems.append(filenameStem(of: value))
            }
        }

        return stems.contains(where: isChromeLogoStem)
    }

    /// Whether a filename stem is a site-chrome logo. Rejects an exact `logo`,
    /// a `-logo`/`_logo` suffix (`site-logo`), and a bare `logo` carrying a
    /// WordPress-style dimension suffix (`logo-300x100`). A descriptive hero
    /// stem where `logo` is one token among several (`gemini-omni-logo-1024x576`)
    /// is intentionally kept — that ambiguity is backstopped by the feed-wide
    /// boilerplate detector for genuinely recurring chrome.
    private static func isChromeLogoStem(_ stem: String) -> Bool {
        if stem == "logo" || stem.hasSuffix("-logo") || stem.hasSuffix("_logo") {
            return true
        }
        let withoutDimensionSuffix = stem.replacingOccurrences(
            of: "[-_]\\d{1,4}x\\d{1,4}$",
            with: "",
            options: .regularExpression
        )
        return withoutDimensionSuffix == "logo"
    }

    /// Last path segment minus its final extension, derived with plain string
    /// slicing rather than `URL(string:)` — we only need the filename, and URL
    /// parsing fails open on unencoded characters (e.g. a raw space).
    private static func filenameStem(of urlOrPath: String) -> String {
        let lastSegment = urlOrPath.split(separator: "/").last.map(String.init) ?? ""
        guard let dot = lastSegment.lastIndex(of: "."), dot != lastSegment.startIndex else {
            return lastSegment
        }
        return String(lastSegment[..<dot])
    }

    /// Query keys image proxies use to carry the origin image URL/filename.
    private static let identityProxyQueryKeys: Set<String> = [
        "url", "u", "image", "img", "src", "file"
    ]
}
