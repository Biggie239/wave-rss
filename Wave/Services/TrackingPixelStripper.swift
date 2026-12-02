import Foundation
import SwiftSoup

/// Removes 1×1 spacer images, base64-GIF placeholders, and known
/// tracking-beacon `<img>` elements from extracted article HTML. Without
/// this the rendered article shows mysterious 1-pixel gaps between
/// paragraphs and the analytics pixels make it into the offline cache.
nonisolated enum TrackingPixelStripper {

    /// Hostname substrings (matched case-insensitively against the full
    /// img URL) that identify a known tracking-beacon service. The list
    /// is conservative — only domains whose primary purpose is analytics
    /// or behavioral tracking. Image-CDNs that publishers genuinely use
    /// for hero photos (cdn.arstechnica.net, images.tagesschau.de, etc.)
    /// are explicitly NOT on this list.
    static let trackerHosts: [String] = [
        "facebook.com/tr",
        "google-analytics.com",
        "googletagmanager.com",
        "doubleclick.net",
        "scorecardresearch.com",
        "hotjar.com",
        "clarity.ms",
        "pixel.wp.com",
        "stats.wp.com",
        "bat.bing.com",
        "analytics.twitter.com",
        "quantserve.com",
        "chartbeat.net",
        "newrelic.com/insights",
        "sentry.io/api"
    ]

    static let stubDataURIMaxLength = 200

    // MARK: - Entry Points

    /// Removes tracker `<img>` elements from a parsed document. Modifies
    /// the document in place; safe to call multiple times.
    static func strip(from document: Document) {
        guard let images = try? document.select("img").array() else { return }
        removeAll(images)
    }

    static func strip(from element: Element) {
        guard let images = try? element.select("img").array() else { return }
        removeAll(images)
    }

    /// Returns true when the `<img>` is a tracking pixel / spacer that
    /// should not survive into the rendered article.
    static func shouldRemove(_ img: Element) -> Bool {
        if isOnePixelSpacer(img) { return true }
        if isHidden(img) { return true }
        if let src = nonEmptyAttr(img, "src") {
            if isStubDataURI(src) { return true }
            if matchesTrackerHost(src) { return true }
        }
        return false
    }

    // MARK: - Heuristics

    private static func isOnePixelSpacer(_ img: Element) -> Bool {
        let width = nonEmptyAttr(img, "width") ?? ""
        let height = nonEmptyAttr(img, "height") ?? ""
        // Match "1", "1px", "01" — anything that parses to <= 1.
        return parseDimension(width) <= 1 && parseDimension(height) <= 1
            && (!width.isEmpty || !height.isEmpty)
    }

    private static func isHidden(_ img: Element) -> Bool {
        guard let style = nonEmptyAttr(img, "style") else { return false }
        let normalized = style.replacingOccurrences(of: " ", with: "").lowercased()
        return normalized.contains("display:none")
            || normalized.contains("visibility:hidden")
            || normalized.contains("opacity:0")
    }

    private static func isStubDataURI(_ src: String) -> Bool {
        guard src.hasPrefix("data:image/") else { return false }
        return src.count < stubDataURIMaxLength
    }

    private static func matchesTrackerHost(_ src: String) -> Bool {
        let lowered = src.lowercased()
        return trackerHosts.contains { lowered.contains($0) }
    }

    // MARK: - Helpers

    private static func parseDimension(_ value: String) -> Int {
        let digits = value.prefix { $0.isNumber }
        return Int(digits) ?? Int.max
    }

    private static func nonEmptyAttr(_ el: Element, _ name: String) -> String? {
        guard let value = try? el.attr(name) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func removeAll(_ images: [Element]) {
        for img in images where shouldRemove(img) {
            try? img.remove()
        }
    }
}
