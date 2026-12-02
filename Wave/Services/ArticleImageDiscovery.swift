import Foundation
import SwiftSoup

/// Hero-image discovery extracted from `ArticleExtractor` — Phase 1
/// of the audit's recommended ArticleExtractor split. Owns the
/// metadata-tag and `srcset`-parsing logic that picks the highest-
/// resolution image available on a publisher page.
///
/// Used by:
/// - `ArticleFullTextService` to upgrade `Article.imageURL` after
///   the web-fetch path completes (page-level og/twitter meta tags
///   aren't carried in feed `<contentEncoded>`, so this only runs
///   when we actually fetched the HTML).
/// - `ReaderView`'s reader-image fallback path (low-res RSS-card
///   image overridden by the article's hero on the detail screen).
///
/// All functions are `nonisolated static` and pure. The extractor
/// keeps a thin instance-method forwarding wrapper so existing call
/// sites (`extractor.extractHighResImage(from:)`) still compile.
enum ArticleImageDiscovery {

    /// Picks the highest-resolution hero image URL from the
    /// supplied article HTML. Priority order:
    /// 1. `<meta property="og:image">` — Open Graph standard, usually
    ///    the publisher's chosen high-res hero.
    /// 2. `<meta name="twitter:image">` — Twitter Card standard,
    ///    similar resolution profile to OG.
    /// 3. Largest URL from the first `<img srcset="...">` (parsed
    ///    by `extractLargestFromSrcset`).
    /// 4. Fallback to the first `<img src="...">`.
    ///
    /// Returns `nil` when none of those produce a parseable URL or
    /// the HTML can't be parsed.
    nonisolated static func extractHighResImage(from html: String) -> URL? {
        guard let document = try? SwiftSoup.parse(html) else { return nil }

        // 1. og:image
        if let ogContent = try? document.select("meta[property=og:image]").first()?.attr("content"),
           !ogContent.isEmpty,
           let url = URL(string: ogContent) {
            return url
        }

        // 2. twitter:image
        if let twitterContent = try? document.select("meta[name=twitter:image]").first()?.attr("content"),
           !twitterContent.isEmpty,
           let url = URL(string: twitterContent) {
            return url
        }

        // 3. Largest from srcset
        if let srcset = try? document.select("img[srcset]").first()?.attr("srcset"),
           !srcset.isEmpty,
           let largest = extractLargestFromSrcset(srcset),
           let url = URL(string: largest) {
            return url
        }

        // 4. First <img src>
        if let src = try? document.select("img[src]").first()?.attr("src"),
           !src.isEmpty,
           let url = URL(string: src) {
            return url
        }

        return nil
    }

    /// Picks the URL with the largest `Nw` width descriptor from a
    /// srcset string of the form `url1 100w, url2 200w, url3 400w`.
    /// Pure parser — no DOM, no networking. Returns `nil` when no
    /// entry has a parseable width descriptor (e.g. density-only
    /// `1x, 2x` srcsets land on the `nil` path because there's no
    /// pixel-width signal to compare).
    nonisolated static func extractLargestFromSrcset(_ srcset: String) -> String? {
        let sources = srcset.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        var largestURL: String?
        var largestWidth = 0

        for source in sources {
            let parts = source.split(whereSeparator: { $0.isWhitespace })
            guard let urlPart = parts.first else { continue }

            // Extract width (e.g., "800w" -> 800)
            if parts.count > 1,
               let widthStr = parts[1].split(whereSeparator: { !$0.isNumber }).first,
               let width = Int(widthStr),
               width > largestWidth {
                largestWidth = width
                largestURL = String(urlPart)
            }
        }

        return largestURL
    }
}
