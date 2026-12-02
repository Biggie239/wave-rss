import Foundation
import SwiftSoup
import UIKit

/// HTML → `[ContentBlock]` converter extracted from
/// `ArticleExtractor` — Phase 2 of the audit's recommended
/// ArticleExtractor split. Owns the per-element walker that turns
/// a cleaned SwiftSoup `Element` tree into the structured block
/// list the SwiftUI Reader binds to.
///
/// The converter does not own *which container to walk* — that's
/// the strategy/orchestration layer in ArticleExtractor. It also
/// does not own *quality scoring* — that's `ContentQualityValidator`,
/// passed in via the init. It takes a cleaned root element and
/// emits blocks; nothing more.
///
/// Nominally a `struct` with a single dependency (the validator) so
/// instances are cheap. Most methods are `nonisolated` instance
/// methods rather than `static` because they read the validator
/// state, but the pure HTML→AttributedString helper is `static`
/// for direct test reach.
nonisolated struct ArticleBlockConverter {

    // MARK: - Dependencies

    /// Forwarded chrome / cluster / table heuristics. Stays passed-in
    /// rather than instantiated internally so unit tests can swap a
    /// stub if needed and the validator's state isn't duplicated.
    let qualityValidator: ContentQualityValidator

    init(qualityValidator: ContentQualityValidator = ContentQualityValidator()) {
        self.qualityValidator = qualityValidator
    }

    // MARK: - HTML → AttributedString

    /// Convert a fragment of HTML to an `AttributedString` while
    /// preserving inline formatting (`<strong>`, `<em>`, `<a>`,
    /// `<code>`, etc.). Uses NSAttributedString's HTML parser
    /// because SwiftSoup's `.text()` drops formatting. Source HTML
    /// foreground colours are stripped so the reading theme's
    /// `.foregroundStyle()` wins; link colours are preserved.
    ///
    /// `nonisolated static` so tests can hit it without a converter
    /// instance.
    nonisolated static func parseHTMLToAttributedString(_ html: String) -> AttributedString {
        // Decode entities first so the NSAttributedString HTML parser
        // sees clean text.
        let decodedHTML = ArticleTextNormalizer.decodeHTMLEntities(html)

        let styledHTML = """
        <html>
        <head>
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>
                body { margin: 0; }
                a { text-decoration: underline; }
            </style>
        </head>
        <body>\(decodedHTML)</body>
        </html>
        """

        guard let data = styledHTML.data(using: .utf8),
              let nsAttr = try? NSAttributedString(
                  data: data,
                  options: [
                      .documentType: NSAttributedString.DocumentType.html,
                      .characterEncoding: String.Encoding.utf8.rawValue
                  ],
                  documentAttributes: nil
              ) else {
            return AttributedString(decodedHTML)
        }

        var attributed = AttributedString(nsAttr)

        // Strip source-HTML foreground colours so the reading theme's
        // `.foregroundStyle()` is respected. Preserve link colours.
        for run in attributed.runs {
            if attributed[run.range].link == nil {
                attributed[run.range].foregroundColor = nil
            }
        }

        return attributed
    }

    // MARK: - Per-element walker

    /// Recursively walk a SwiftSoup `Element` and append
    /// `ContentBlock`s in document order. Mirrors
    /// `ReadabilityExtractor.extractContentBlocks` so the two paths
    /// produce consistent output, with the chrome-paragraph
    /// filtering this fallback path historically provided.
    func processElement(_ el: Element, into blocks: inout [ContentBlock]) {
        let tag = el.tagName().lowercased()

        switch tag {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(String(tag.dropFirst())) ?? 1
            let raw = (try? el.html()) ?? ""
            let text = Self.parseHTMLToAttributedString(raw)
            let plain = String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.isEmpty {
                blocks.append(.heading(level: level, text: text))
            }

        case "p":
            let raw = (try? el.html()) ?? ""
            let text = Self.parseHTMLToAttributedString(raw)
            let plainText = String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines)

            guard plainText.count > 30 else { return }
            guard !qualityValidator.isLikelyChromeText(plainText) else { return }

            // Skip short paragraphs that look like metadata or navigation junk
            if plainText.count < 150 {
                let isJunk = Self.junkParagraphIndicators.contains { plainText.localizedCaseInsensitiveContains($0) }
                if isJunk { return }
            }

            blocks.append(.paragraph(text))

        case "blockquote":
            let raw = (try? el.html()) ?? ""
            // Twitter ships embeds as <blockquote class="twitter-tweet">
            // containing the fallback text + a link to the status.
            // Route those to .embed so the renderer can show a native
            // preview card instead of the unloadable widget script.
            if EmbedReplacer.isTwitterBlockquote(raw) {
                let outer = (try? el.outerHtml()) ?? raw
                blocks.append(.embed(html: outer, estimatedHeight: 220))
            } else {
                let text = Self.parseHTMLToAttributedString(raw)
                if String(text.characters).count > 10 {
                    blocks.append(.blockquote(text))
                }
            }

        case "ul":
            let items = extractListItems(from: el)
            if shouldKeepList(element: el, items: items) {
                blocks.append(.bulletList(items))
            }

        case "ol":
            let items = extractListItems(from: el)
            if shouldKeepList(element: el, items: items) {
                blocks.append(.numberedList(items))
            }

        case "hr":
            blocks.append(.horizontalRule)

        case "pre":
            let code = (try? el.text()) ?? ""
            if !code.isEmpty {
                blocks.append(.codeBlock(code))
            }

        case "code":
            // Only treat top-level <code> as code block (not inline
            // <code> within <p>).
            if el.parent()?.tagName().lowercased() != "p" {
                let code = (try? el.text()) ?? ""
                if !code.isEmpty {
                    blocks.append(.codeBlock(code))
                }
            }

        case "img":
            // LazyImageResolver walks the data-src / data-srcset /
            // picture / noscript / Medium / Substack chain so
            // lazy-loaded placeholders resolve to the real high-res
            // URL instead of a 1-pixel stub.
            if let resolved = LazyImageResolver.resolveURL(for: el),
               let url = URL(string: resolved) {
                let caption = try? el.attr("alt")
                blocks.append(.image(url: url, caption: caption?.isEmpty == true ? nil : caption))
            }

        case "figure":
            // Recurse to find img + caption inside the figure.
            for child in el.children() {
                processElement(child, into: &blocks)
            }

        case "table":
            appendTableBlock(from: el, into: &blocks)

        case "iframe":
            // Reconstruct an iframe tag with its attributes for embed
            // rendering. The Reader's WebContentBlockView sanitizer
            // is what enforces the iframe-host allowlist downstream.
            var tagHTML = "<iframe"
            if let attrs = el.getAttributes() {
                for attr in attrs {
                    tagHTML += " \(attr.getKey())=\"\(attr.getValue())\""
                }
            }
            tagHTML += "></iframe>"
            let heightStr = (try? el.attr("height")) ?? ""
            let height: CGFloat = Double(heightStr).map { CGFloat($0) } ?? 300
            blocks.append(.embed(html: tagHTML, estimatedHeight: height))

        case "video":
            if let src = try? el.attr("src"), !src.isEmpty, let videoURL = URL(string: src) {
                let posterStr = try? el.attr("poster")
                let posterURL = posterStr.flatMap { $0.isEmpty ? nil : URL(string: $0) }
                blocks.append(.video(url: videoURL, posterURL: posterURL))
            }

        default:
            // Recursively process children for container elements
            // (body, div, section, etc.).
            for child in el.children() {
                processElement(child, into: &blocks)
            }
        }
    }

    // MARK: - Table assembly

    private func appendTableBlock(from el: Element, into blocks: inout [ContentBlock]) {
        var headers: [String] = []
        var rows: [[String]] = []
        if let trElements = try? el.select("tr").array() {
            for tr in trElements {
                let thCells = tr.children()
                    .filter { $0.tagName().lowercased() == "th" }
                    .compactMap { try? $0.text() }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if !thCells.isEmpty {
                    headers.append(contentsOf: thCells)
                }
                let tdCells = tr.children()
                    .filter { $0.tagName().lowercased() == "td" }
                    .compactMap { try? $0.text() }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if !tdCells.isEmpty {
                    rows.append(tdCells)
                }
            }
        }
        let linkElements = (try? el.select("a").array()) ?? []
        let shortLinkCount = linkElements.filter {
            (((try? $0.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).count < 24
        }.count
        let tableText = (headers + rows.flatMap { $0 }).joined(separator: " ")
        let textLength = max(tableText.count, 1)
        let linkTextLength = linkElements.reduce(0) { partialResult, link in
            partialResult + (((try? link.text()) ?? "").count)
        }
        let classTokens = ArticleExtractor.tokenize((try? el.className()) ?? "")
            .union(ArticleExtractor.tokenize((try? el.attr("id")) ?? ""))

        if qualityValidator.shouldKeepTable(
            headers: headers,
            rows: rows,
            linkCount: linkElements.count,
            shortLinkCount: shortLinkCount,
            linkDensity: Double(linkTextLength) / Double(textLength),
            classTokens: classTokens
        ) {
            blocks.append(.table(headers: headers, rows: rows))
        }
    }

    // MARK: - List item extraction

    /// Extract `<li>` items from a `<ul>` / `<ol>` element with
    /// nav-keyword filtering. Same heuristic spirit as
    /// `ArticleTextNormalizer.filterNavigationBullets`, but operating
    /// on AttributedString items rather than plain-text lines.
    func extractListItems(from listElement: Element) -> [AttributedString] {
        var items: [AttributedString] = []

        let liElements = listElement.children().filter { $0.tagName().lowercased() == "li" }
        for li in liElements {
            let raw = (try? li.html()) ?? ""
            let text = Self.parseHTMLToAttributedString(raw)
            let textString = String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines)

            if textString.isEmpty { continue }
            if textString.count < 5 { continue }

            let lowercased = textString.lowercased()
            let isSingleWord = !textString.contains(" ") && textString.count < 25
            let isNavKeyword = Self.listNavigationKeywords.contains(lowercased)

            // Single short word that's a nav keyword → drop.
            if isSingleWord && isNavKeyword {
                continue
            }

            // Multi-word content that exactly matches a nav keyword
            // (e.g., "sign in" as a 2-word link) → drop.
            if Self.listNavigationKeywords.contains(lowercased) {
                continue
            }

            // Short single-word items that prefix/suffix-match a nav
            // keyword (e.g., "Apple" → matches "apple" prefix) → drop.
            if textString.count < 20 && !textString.contains(" ") {
                if Self.listNavigationKeywords.contains(where: { lowercased.hasPrefix($0) || lowercased.hasSuffix($0) }) {
                    continue
                }
            }

            // Pattern-based filtering for newsletter / form / legal content.
            var shouldSkip = false
            for pattern in Self.listSkipPatterns {
                if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                   regex.firstMatch(in: lowercased, range: NSRange(lowercased.startIndex..., in: lowercased)) != nil {
                    shouldSkip = true
                    break
                }
            }
            if shouldSkip { continue }

            items.append(text)
        }

        return items
    }

    /// Decide whether a `<ul>` / `<ol>` is article content vs a
    /// chrome cluster (link list, footer nav, share buttons, …).
    /// Forwards to `ContentQualityValidator.isLikelyChromeCluster`
    /// with the link-density + class-token signals computed here.
    func shouldKeepList(element: Element, items: [AttributedString]) -> Bool {
        guard !items.isEmpty else { return false }

        let text = items.map { String($0.characters) }.joined(separator: " ")
        let linkElements = (try? element.select("a").array()) ?? []
        let shortLinkCount = linkElements.filter {
            (((try? $0.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).count < 24
        }.count
        let textLength = max(text.count, 1)
        let linkTextLength = linkElements.reduce(0) { partialResult, link in
            partialResult + (((try? link.text()) ?? "").count)
        }
        let classTokens = ArticleExtractor.tokenize((try? element.className()) ?? "")
            .union(ArticleExtractor.tokenize((try? element.attr("id")) ?? ""))

        return !qualityValidator.isLikelyChromeCluster(
            text: text,
            linkCount: linkElements.count,
            shortLinkCount: shortLinkCount,
            listItemCount: items.count,
            paragraphCount: 0,
            linkDensity: Double(linkTextLength) / Double(textLength),
            classTokens: classTokens
        )
    }

    // MARK: - Junk-paragraph indicators

    /// Substrings that mark a short paragraph (<150 chars) as
    /// chrome rather than article content. Case-insensitive
    /// `localizedCaseInsensitiveContains` match — order doesn't
    /// matter, all are checked.
    private static let junkParagraphIndicators: [String] = [
        "Comment", "Kommentar", "Share this", "Teilen",
        "Follow us", "Subscribe", "Newsletter",
        "Read more", "Mehr lesen", "See also",
        "Related:", "Tags:", "Filed under",
        "©", "All rights reserved", "Alle Rechte"
    ]

    // MARK: - List nav-keyword set + skip patterns

    /// Lower-cased list-item text values that mark an `<li>` as
    /// chrome rather than article content. Mirrors the
    /// `ArticleTextNormalizer.filterNavigationBullets` keyword set
    /// — kept as a separate copy here because the matching context
    /// is different (list-item AttributedString vs plain-text
    /// bullet line).
    private static let listNavigationKeywords: Set<String> = [
        "home", "tech", "features", "gadgets", "link", "share", "gift",
        "about", "contact", "menu", "search", "subscribe", "login",
        "sign in", "sign up", "register", "newsletter", "more",
        "news", "sports", "entertainment", "culture", "science",
        "business", "politics", "opinion", "video", "podcasts",
        "follow", "like", "tweet", "facebook", "twitter", "x", "instagram",
        "youtube", "tiktok", "reddit", "email", "print", "save",
        "comments", "reply", "copy", "copy link", "bookmark", "read more",
        "x.com", "e-mail", "mail", "messenger",
        "pinterest", "flipboard", "threads", "whatsapp", "telegram",
        "linkedin", "tumblr", "bluesky", "mastodon",
        "trending", "popular", "latest", "top stories", "editors picks",
        "report", "policy", "reviews", "guides", "deals", "how-to",
        "creator", "creators", "gaming", "ai", "apple", "google",
        "microsoft", "amazon", "meta", "samsung", "crypto", "nft",
        "climate", "space", "health", "transportation", "security",
        "apps", "web", "social", "streaming", "movies", "tv", "music",
        "part of", "see all", "see all updates", "related", "also read",
        "advertise", "privacy", "terms", "cookie", "accessibility",
        "register now", "subscribe now", "join now", "join free",
        "email (required)", "email address", "your email", "enter email",
        "most popular", "most read", "top stories", "trending now",
        "more of", "read next", "up next", "you may also like",
        "recommended for you", "popular now", "editors' picks",
        "what to read next", "don't miss", "you might like",
        "by submitting", "terms and privacy", "privacy notice",
        "advertiser content", "sponsored content", "advertisement",
        "privacy policy", "terms of service", "terms of use",
        "all stories", "view all", "load more", "show more",
        "previous", "next", "back to top", "go to top",
        "link kopieren", "weitere optionen zum teilen", "zur merkliste hinzufügen",
        "zur merkliste hinzufuegen", "artikel anhören", "artikel anhoeren"
    ]

    /// Regex patterns identifying newsletter / form / legal list
    /// items that should always be dropped.
    private static let listSkipPatterns: [String] = [
        "^by submitting",
        "^advertiser content",
        "^sponsored",
        "^sign up for",
        "^subscribe to",
        "^get the .* newsletter",
        "^enter your email",
        "^email \\(required\\)",
        "^terms and privacy",
        "^privacy policy"
    ]
}
