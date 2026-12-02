import Foundation
import SwiftSoup
import os

/// Tag/attribute allowlist sanitizer for publisher HTML rendered in
/// `WebContentBlockView`. Hardens the inline-WebView fallback against
/// remote-resource leaks (tracking pixels, drive-by CSS imports,
/// untrusted iframes) and surviving XSS vectors that JS-disabled
/// WebKit alone does not block (e.g. inline `style` with `url(...)`,
/// `<meta http-equiv="refresh">`, untrusted `<form>` posts).
///
/// Strategy:
/// 1. Parse with SwiftSoup → `parseBodyFragment`.
/// 2. **Drop phase** — remove the entire subtree of any `dropEntirely`
///    tag (`script`, `style`, `meta`, `form`, …).
/// 3. **Unwrap phase** — for any element whose tag isn't on the
///    allowlist, promote its children to siblings and remove the
///    wrapper. Repeats until the tree is stable.
/// 4. **Attribute phase** — for every surviving element, drop attributes
///    not on the per-tag allowlist (no `style`, no `on*` handlers).
///    Run URL-scheme allowlist on `href` / `src` / `srcset`.
///    Replace iframes with hosts outside the embed allowlist by an
///    inert `<div class="wave-blocked-embed">` placeholder.
///
/// On parse failure the sanitizer returns `""` so the caller renders
/// an empty fallback rather than raw publisher markup.
///
/// The function is pure and synchronous — safe to call from any actor.
enum HTMLSanitizer {
    private static let log = Logger(subsystem: "com.buildingvibes.Wave", category: "HTMLSanitizer")

    // MARK: - Allowlists

    /// Tags whose content we keep (after attribute filtering).
    /// Anything outside this set is unwrapped (children promoted) or
    /// dropped entirely (see `dropEntirely`).
    private static let allowedTags: Set<String> = [
        // structure
        "p", "div", "span", "br", "hr", "section", "article",
        "h1", "h2", "h3", "h4", "h5", "h6",
        "ul", "ol", "li", "dl", "dt", "dd",
        "blockquote", "pre", "code", "kbd", "samp", "var",
        "figure", "figcaption",
        // tables
        "table", "thead", "tbody", "tfoot", "tr", "th", "td", "caption", "colgroup", "col",
        // inline
        "strong", "em", "b", "i", "u", "s", "del", "ins", "mark",
        "small", "sub", "sup", "cite", "q", "abbr", "time",
        // links/media
        "a", "img", "picture", "source", "video", "audio",
        // embeds (host-allowlisted in `enforceIframeHost`)
        "iframe"
    ]

    /// Tags whose **entire subtree** is removed (children too).
    /// Anything else not on `allowedTags` is unwrapped — children are
    /// promoted so that publishers wrapping content in custom elements
    /// (`<custom-foo>`) still render their text.
    private static let dropEntirely: Set<String> = [
        "script", "style", "link", "meta", "base", "noscript",
        "object", "embed", "applet", "form", "input", "textarea",
        "select", "button", "template", "head"
    ]

    /// Attributes always allowed on any kept tag (excluding `style`
    /// and `on*`, both dangerous).
    private static let globalAttributes: Set<String> = [
        "id", "class", "dir", "lang", "title", "role"
    ]

    /// Per-tag attribute allowlist (added on top of `globalAttributes`).
    private static let tagAttributes: [String: Set<String>] = [
        "a":          ["href", "target", "rel"],
        "img":        ["src", "alt", "srcset", "sizes", "width", "height", "loading"],
        "iframe":     ["src", "width", "height", "allow", "allowfullscreen", "frameborder", "scrolling", "loading", "referrerpolicy", "sandbox"],
        "video":      ["src", "controls", "poster", "preload", "width", "height", "muted", "playsinline"],
        "audio":      ["src", "controls", "preload"],
        "source":     ["src", "srcset", "type", "media", "sizes"],
        "table":      ["summary"],
        "th":         ["colspan", "rowspan", "scope", "headers"],
        "td":         ["colspan", "rowspan", "headers"],
        "col":        ["span"],
        "colgroup":   ["span"],
        "ol":         ["start", "type", "reversed"],
        "li":         ["value"],
        "time":       ["datetime"],
        "blockquote": ["cite"],
        "q":          ["cite"]
    ]

    /// Hosts whose iframes we trust enough to render. Anything else
    /// becomes a placeholder.
    private static let iframeHostAllowlist: Set<String> = [
        "www.youtube.com", "youtube.com", "youtu.be",
        "www.youtube-nocookie.com", "youtube-nocookie.com",
        "player.vimeo.com", "vimeo.com",
        "open.spotify.com", "spotify.com",
        "twitter.com", "platform.twitter.com",
        "x.com", "platform.x.com",
        "w.soundcloud.com", "soundcloud.com",
        "www.tiktok.com", "tiktok.com",
        "www.instagram.com", "instagram.com",
        "player.twitch.tv", "twitch.tv",
        "giphy.com", "media.giphy.com",
        "codepen.io", "codesandbox.io"
    ]

    // MARK: - Public API

    /// Returns sanitized HTML safe for `WKWebView.loadHTMLString`. On
    /// parse failure returns an empty string so the caller renders an
    /// empty fallback rather than raw publisher markup.
    static func sanitize(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        do {
            let doc = try SwiftSoup.parseBodyFragment(html)
            guard let body = doc.body() else { return "" }

            try dropDangerousSubtrees(in: body)
            try unwrapUnknownTags(in: body)
            try sanitizeAttributesAndIframes(in: body)
            try removeComments(in: body)

            return try body.html()
        } catch {
            log.error("Sanitize failed: \(error.localizedDescription, privacy: .public)")
            return ""
        }
    }

    // MARK: - Phase 1: drop subtrees

    private static func dropDangerousSubtrees(in body: Element) throws {
        for element in try body.getAllElements().array() {
            let tag = element.tagName().lowercased()
            if dropEntirely.contains(tag) {
                try element.remove()
            }
        }
    }

    // MARK: - Phase 2: unwrap unknown tags

    /// Repeat until the tree is stable. Each pass promotes children of
    /// any non-allowed tag (and non-dropped, since those are gone) to
    /// siblings, then drops the empty wrapper. Multiple passes are
    /// needed when unknown tags are nested.
    private static func unwrapUnknownTags(in body: Element) throws {
        var changed = true
        var safetyBudget = 32 // guards against pathological deep nesting
        while changed && safetyBudget > 0 {
            changed = false
            safetyBudget -= 1
            for element in try body.getAllElements().array() {
                if element === body { continue }
                let tag = element.tagName().lowercased()
                if !allowedTags.contains(tag) && !dropEntirely.contains(tag) {
                    try element.unwrap()
                    changed = true
                }
            }
        }
    }

    // MARK: - Phase 3: per-element attribute sanitize + iframe host check

    private static func sanitizeAttributesAndIframes(in body: Element) throws {
        for element in try body.getAllElements().array() {
            let tag = element.tagName().lowercased()
            guard allowedTags.contains(tag) else { continue }

            try sanitizeAttributes(of: element, tag: tag)

            if tag == "iframe" {
                try enforceIframeHost(on: element)
            }
        }
    }

    private static func sanitizeAttributes(of element: Element, tag: String) throws {
        let allowedForTag = (tagAttributes[tag] ?? []).union(globalAttributes)

        let attrKeys = element.getAttributes()?.asList().map { $0.getKey() } ?? []
        for key in attrKeys {
            let lower = key.lowercased()

            if lower.hasPrefix("on") {
                try element.removeAttr(key)
                continue
            }
            if lower == "style" {
                try element.removeAttr(key)
                continue
            }
            if !allowedForTag.contains(lower) {
                try element.removeAttr(key)
                continue
            }

            if lower == "href" {
                try validateHref(on: element, key: key)
            } else if lower == "src" {
                try validateSrc(on: element, tag: tag, key: key)
            } else if lower == "srcset" {
                try validateSrcset(on: element, key: key)
            }
        }

        if tag == "a", element.hasAttr("target") {
            // Tabnabbing defense.
            try element.attr("rel", "noopener noreferrer")
        }

        if tag == "img", !element.hasAttr("loading") {
            try element.attr("loading", "lazy")
        }
    }

    // MARK: - URL scheme validation

    private static func validateHref(on element: Element, key: String) throws {
        let raw = try element.attr(key).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = URL(string: raw)?.scheme?.lowercased() else {
            // Relative or scheme-less — keep (with baseURL=nil it is inert).
            return
        }
        let allowed: Set<String> = ["http", "https", "mailto", "tel"]
        if !allowed.contains(scheme) {
            try element.removeAttr(key)
        }
    }

    private static func validateSrc(on element: Element, tag: String, key: String) throws {
        let raw = try element.attr(key).trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()

        if tag == "img" {
            if lower.hasPrefix("data:image/") || lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("//") {
                return
            }
            // Anything with a non-http scheme (file:, javascript:, etc.) is dropped.
            if let scheme = URL(string: raw)?.scheme?.lowercased(),
               !["http", "https"].contains(scheme) {
                try element.removeAttr(key)
            }
            return
        }

        // Iframe / video / audio / source — strict http(s).
        if let scheme = URL(string: raw)?.scheme?.lowercased(),
           !["http", "https"].contains(scheme) {
            try element.removeAttr(key)
        }
    }

    private static func validateSrcset(on element: Element, key: String) throws {
        let raw = try element.attr(key)
        let parts = raw.split(separator: ",")
        var keptEntries: [String] = []
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = trimmed.split(separator: " ", maxSplits: 1).first.map(String.init) ?? trimmed
            let lower = url.lowercased()
            if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("//") || lower.hasPrefix("data:image/") {
                keptEntries.append(trimmed)
            }
        }
        if keptEntries.isEmpty {
            try element.removeAttr(key)
        } else {
            try element.attr(key, keptEntries.joined(separator: ", "))
        }
    }

    // MARK: - Iframe host enforcement

    private static func enforceIframeHost(on element: Element) throws {
        let src = try element.attr("src")
        guard
            let url = URL(string: src),
            let host = url.host?.lowercased(),
            iframeHostAllowlist.contains(host)
        else {
            try element.replaceWith(makeBlockedEmbedPlaceholder())
            return
        }
        // Strict sandbox even for allowlisted hosts.
        try element.attr("sandbox", "allow-scripts allow-same-origin allow-popups allow-forms")
        try element.attr("referrerpolicy", "no-referrer")
    }

    private static func makeBlockedEmbedPlaceholder() -> Element {
        let element = Element(Tag("div"), "")
        _ = try? element.attr("class", "wave-blocked-embed")
        _ = try? element.text(NSLocalizedString("Eingebetteter Inhalt blockiert", comment: ""))
        return element
    }

    // MARK: - Comments

    private static func removeComments(in body: Element) throws {
        // Comments are siblings of elements, not in `getAllElements()`.
        // Walk every node and drop comment nodes.
        for node in body.getChildNodes() {
            try removeCommentNodes(in: node)
        }
    }

    private static func removeCommentNodes(in node: Node) throws {
        if node.nodeName() == "#comment" {
            try node.remove()
            return
        }
        for child in node.getChildNodes() {
            try removeCommentNodes(in: child)
        }
    }
}
