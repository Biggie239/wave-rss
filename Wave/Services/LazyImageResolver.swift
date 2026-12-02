import Foundation
import SwiftSoup

/// Resolves the real image URL for an `<img>` element across the dozen-odd
/// lazy-loading conventions modern publishers use. Without this, articles
/// from WordPress / Medium / Substack / Ghost render with blank slots
/// because their `src` attribute is a placeholder stub and the actual URL
/// lives in `data-src`, `data-srcset`, a `<picture><source>`, or an
/// obfuscated JSON `data-attrs` blob.
///
/// Known limitation: the `<noscript><img src="…"/></noscript>` fallback
/// pattern is *not* supported here because the chrome-cleanup pass strips
/// `<noscript>` early (it can also wrap "JavaScript required" text that
/// would pollute the extracted body). A future Phase 3 iteration could
/// add a noscript-hoisting pre-pass that copies the inner `<img src>` to
/// a `data-noscript-fallback` attribute before strip.
nonisolated enum LazyImageResolver {

    // MARK: - Tunables

    /// Lazy-load attributes in priority order. Most-specific naming
    /// conventions first; the `data-*` family overlaps a lot, so we walk
    /// the list and take the first non-stub value.
    static let lazyAttributes: [String] = [
        "data-src",            // Lozad.js, Vanilla Lazy, jQuery Lazy default
        "data-original",       // jQuery Lazy Load (older default)
        "data-lazy-src",       // WP plugin a3-lazy-load and friends
        "data-hi-res-src",     // Vox Media / The Verge
        "data-full-src",       // various CMSes for HD variants
        "data-img-src",        // Adobe Experience Manager
        "data-actualsrc",      // Zhihu and copycats
        "data-delayed-url",    // legacy LazyLoad XT
        "data-url"             // generic custom CMSes
    ]

    /// Base64 data URIs below this size are treated as placeholder spacers
    /// (typical 1×1 GIF spacer is ~80 bytes; nothing real fits in 200).
    static let stubDataURIMaxLength = 200

    // MARK: - Entry Point

    /// Returns the best-effort real URL for an image element. The walk is:
    /// site-specific (Medium / Substack JSON) → lazy-load attributes →
    /// data-srcset → srcset → `<picture><source>` siblings → standard `src`
    /// (only if it isn't a placeholder stub) → `<noscript>` fallback.
    static func resolveURL(for img: Element) -> String? {
        if let url = siteSpecificURL(for: img) {
            return url
        }

        for attr in lazyAttributes {
            if let value = nonEmptyAttr(img, attr), !isStubURL(value) {
                return value
            }
        }

        if let dataSrcset = nonEmptyAttr(img, "data-srcset"),
           let largest = largestFromSrcset(dataSrcset) {
            return largest
        }

        if let srcset = nonEmptyAttr(img, "srcset"),
           let largest = largestFromSrcset(srcset) {
            return largest
        }

        if let picture = img.parent(), picture.tagName().lowercased() == "picture" {
            if let url = pictureSourceURL(in: picture) {
                return url
            }
        }

        if let src = nonEmptyAttr(img, "src"), !isStubURL(src) {
            return src
        }

        return nil
    }

    // MARK: - Site-Specific

    /// Medium serves `/max/60/` thumbnails as low-res placeholders inside
    /// `<img src>`; the real high-res URL is the same path with `/max/2000/`.
    /// Substack serialises `{"src":"…"}` JSON into the `data-attrs`
    /// attribute and lazy-loads the placeholder src.
    private static func siteSpecificURL(for img: Element) -> String? {
        if let src = nonEmptyAttr(img, "src"), src.contains("/max/60/") {
            return src.replacingOccurrences(of: "/max/60/", with: "/max/2000/")
        }

        if let attrs = nonEmptyAttr(img, "data-attrs") {
            // JSON-encoded; look for "src":"…" robustly enough that escaped
            // forward slashes don't break the extracted URL.
            let pattern = "\"src\"\\s*:\\s*\"([^\"]+)\""
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: attrs, range: NSRange(attrs.startIndex..., in: attrs)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: attrs) {
                return String(attrs[range])
                    .replacingOccurrences(of: "\\u002F", with: "/")
                    .replacingOccurrences(of: "\\/", with: "/")
            }
        }

        return nil
    }

    // MARK: - Picture

    private static func pictureSourceURL(in picture: Element) -> String? {
        for source in picture.children() where source.tagName().lowercased() == "source" {
            if let dataSrcset = nonEmptyAttr(source, "data-srcset"),
               let largest = largestFromSrcset(dataSrcset) {
                return largest
            }
            if let srcset = nonEmptyAttr(source, "srcset"),
               let largest = largestFromSrcset(srcset) {
                return largest
            }
            if let src = nonEmptyAttr(source, "src"), !isStubURL(src) {
                return src
            }
        }
        return nil
    }

    // MARK: - srcset parser

    /// Picks the URL with the largest `Nw` width descriptor from a srcset
    /// value. Falls back to the first URL if no width descriptors are
    /// present (pixel-density-only srcsets like `"url1 1x, url2 2x"` aren't
    /// width-comparable, so first-wins is the safe default).
    static func largestFromSrcset(_ srcset: String) -> String? {
        let entries = srcset
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }

        var bestURL: String?
        var bestWidth = 0

        for entry in entries {
            let parts = entry.split(whereSeparator: { $0.isWhitespace })
            guard let url = parts.first.map(String.init), !url.isEmpty else { continue }
            if bestURL == nil { bestURL = url }

            // Only treat `Nw` as a width comparator. Pixel-density
            // descriptors (`Nx`) are intentionally ignored — they describe
            // device-pixel-ratio targeting, not absolute size, so picking
            // the largest `x` descriptor would be wrong on a 1x device.
            guard parts.count > 1 else { continue }
            let descriptor = String(parts[1])
            guard descriptor.hasSuffix("w"),
                  let width = Int(descriptor.dropLast()),
                  width > bestWidth else {
                continue
            }
            bestWidth = width
            bestURL = url
        }

        return bestURL
    }

    // MARK: - Stub detection

    /// Filename patterns for marketing-CTA "badge" images publishers
    /// embed inline (often in light + dark variants back-to-back). They
    /// don't carry article information and read as duplicate clutter,
    /// so they're treated as stubs. Phase 7b — Round-1 #4.
    static let promoBadgePatterns: [String] = [
        "google-preferred-source",
        "preferred-source-badge",
        "preferred-source-on-google",
        "preferred_source",
        "add-to-google-news",
        "follow-on-google-news",
        "subscribe-badge",
        "follow-us-badge"
    ]

    static func isStubURL(_ url: String) -> Bool {
        if url.hasPrefix("data:") {
            return url.count < stubDataURIMaxLength
        }
        let lowered = url.lowercased()
        if lowered.contains("/transparent.gif") || lowered.contains("/blank.gif")
            || lowered.contains("/spacer.gif") || lowered.contains("/placeholder.") {
            return true
        }
        if promoBadgePatterns.contains(where: { lowered.contains($0) }) {
            return true
        }
        return false
    }

    // MARK: - Helpers

    private static func nonEmptyAttr(_ el: Element, _ name: String) -> String? {
        guard let value = try? el.attr(name) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
