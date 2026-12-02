import Foundation
import SwiftSoup

/// A Readability-style content extractor using SwiftSoup DOM parsing and scoring.
/// It keeps the existing Swift-only implementation, but now uses paragraph-to-ancestor
/// scoring, sibling merging, and conditional cleanup similar to the Mozilla approach.
nonisolated struct ReadabilityExtractor {
    private let qualityValidator = ContentQualityValidator()

    // MARK: - Scoring Constants

    private struct ScoringWeights {
        static let articleTag: Double = 25
        static let mainTag: Double = 25
        static let sectionTag: Double = 15
        static let divTag: Double = 5

        static let contentClass: Double = 25
        static let shortContentPenalty: Double = -15
    }

    private let positivePatterns: Set<String> = [
        "article", "body", "content", "entry", "main", "page", "post",
        "text", "blog", "story", "hentry", "prose", "copy"
    ]

    private let negativePatterns: Set<String> = [
        "sidebar", "nav", "navigation", "menu",
        "ad", "ads", "advertisement", "social", "share", "sharing",
        "comment", "comments",
        "related", "recommended", "popular", "trending", "subscribe",
        "newsletter", "signup", "toolbar", "widget", "modal",
        "popup", "banner", "promo", "sponsor", "meta", "breadcrumb",
        "pagination", "pager", "byline", "bio",
        "disclaimer", "badge", "visitor",
        "category", "categories", "archive"
    ]

    private let removeTags: Set<String> = [
        "nav", "footer", "header", "aside", "form", "noscript", "script", "style"
    ]

    // MARK: - Main Extraction Method

    func extract(from html: String, baseURL: URL? = nil) -> ExtractedArticle {
        guard let document = try? SwiftSoup.parse(html) else {
            return ExtractedArticle(title: nil, content: "", textContent: "", contentBlocks: [])
        }

        removeUnwantedElements(from: document)

        guard let body = document.body() else {
            return ExtractedArticle(title: nil, content: "", textContent: "", contentBlocks: [])
        }

        let candidates = scoreCandidates(in: body)
        guard let best = selectBestCandidate(candidates),
              let articleElement = buildArticleElement(from: best) else {
            return ExtractedArticle(title: nil, content: "", textContent: "", contentBlocks: [])
        }

        cleanConditionally(in: articleElement)

        let blocks = extractContentBlocks(from: articleElement)
        let textContent = ((try? articleElement.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let content = (try? articleElement.html()) ?? ""

        return ExtractedArticle(
            title: extractTitle(from: document),
            content: content,
            textContent: textContent,
            contentBlocks: blocks
        )
    }

    // MARK: - Candidate

    private struct ScoredCandidate {
        let element: Element
        var score: Double
    }

    // MARK: - Element Removal

    private func removeUnwantedElements(from document: Document) {
        // Remove tracker beacons up front so they don't influence the
        // candidate scoring or get hoisted as the article hero image.
        TrackingPixelStripper.strip(from: document)

        for tag in removeTags {
            if let elements = try? document.select(tag) {
                for element in elements {
                    try? element.remove()
                }
            }
        }

        guard let allElements = try? document.getAllElements() else { return }

        for element in allElements {
            guard element.parent() != nil else { continue }

            let classTokens = tokenize(attribute: "class", of: element)
            let idTokens = tokenize(attribute: "id", of: element)
            let allTokens = classTokens.union(idTokens)

            if !allTokens.isDisjoint(with: negativePatterns) {
                try? element.remove()
            }
        }
    }

    private func tokenize(attribute: String, of element: Element) -> Set<String> {
        guard let value = try? element.attr(attribute), !value.isEmpty else {
            return []
        }
        let separators = CharacterSet(charactersIn: " -_")
        return Set(
            value.lowercased()
                .components(separatedBy: separators)
                .filter { !$0.isEmpty }
        )
    }

    // MARK: - Scoring

    private func scoreCandidates(in body: Element) -> [ScoredCandidate] {
        var candidates: [ObjectIdentifier: ScoredCandidate] = [:]
        let contentNodes = (try? body.select("p, pre, td, blockquote").array()) ?? []

        for node in contentNodes {
            let text = ((try? node.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 25 else { continue }
            guard let parent = node.parent() else { continue }

            let commaCount = text.filter { $0 == "," }.count
            let lengthBonus = min(Double(text.count / 100), 3.0)
            let contentScore = 1.0 + Double(commaCount) + lengthBonus

            addScore(contentScore, to: parent, candidates: &candidates)

            if let grandparent = parent.parent() {
                addScore(contentScore / 2.0, to: grandparent, candidates: &candidates)
            }
        }

        return candidates.values.map { candidate in
            var scored = candidate
            scored.score += classWeight(for: candidate.element)
            scored.score += tagWeight(for: candidate.element)

            let textLength = ((try? candidate.element.text()) ?? "").count
            if textLength < 200 {
                scored.score += ScoringWeights.shortContentPenalty
            }

            scored.score *= 1.0 - min(linkDensity(for: candidate.element), 0.85)
            return scored
        }
    }

    private func addScore(
        _ additionalScore: Double,
        to element: Element,
        candidates: inout [ObjectIdentifier: ScoredCandidate]
    ) {
        let key = ObjectIdentifier(element)
        if var candidate = candidates[key] {
            candidate.score += additionalScore
            candidates[key] = candidate
        } else {
            candidates[key] = ScoredCandidate(element: element, score: additionalScore)
        }
    }

    private func tagWeight(for element: Element) -> Double {
        switch element.tagName().lowercased() {
        case "article": return ScoringWeights.articleTag
        case "main": return ScoringWeights.mainTag
        case "section": return ScoringWeights.sectionTag
        case "div": return ScoringWeights.divTag
        default: return 0
        }
    }

    private func classWeight(for element: Element) -> Double {
        let classTokens = tokenize(attribute: "class", of: element)
        let idTokens = tokenize(attribute: "id", of: element)
        let allTokens = classTokens.union(idTokens)

        var score = 0.0
        for pattern in positivePatterns where allTokens.contains(pattern) {
            score += ScoringWeights.contentClass
        }
        for pattern in negativePatterns where allTokens.contains(pattern) {
            score -= ScoringWeights.contentClass
        }

        return score
    }

    private func linkDensity(for element: Element) -> Double {
        let text = (try? element.text()) ?? ""
        guard !text.isEmpty else { return 0 }
        let linkText = (try? element.select("a").text()) ?? ""
        return Double(linkText.count) / Double(text.count)
    }

    // MARK: - Candidate Selection

    private func selectBestCandidate(_ candidates: [ScoredCandidate]) -> ScoredCandidate? {
        guard !candidates.isEmpty else { return nil }
        return candidates.max { $0.score < $1.score }
    }

    private func buildArticleElement(from best: ScoredCandidate) -> Element? {
        let bestIdentifier = ObjectIdentifier(best.element)
        let siblingThreshold = max(10.0, best.score * 0.2)
        let siblings = best.element.parent()?.children().array() ?? [best.element]
        var mergedHTML: [String] = []

        for sibling in siblings {
            let siblingIdentifier = ObjectIdentifier(sibling)
            let siblingText = ((try? sibling.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let siblingParagraphCount = (try? sibling.select("p").size()) ?? 0
            let siblingListItemCount = (try? sibling.select("li").size()) ?? 0
            let linkElements = (try? sibling.select("a").array()) ?? []
            let shortLinkCount = linkElements.filter {
                (((try? $0.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).count < 24
            }.count
            let classTokens = tokenize(attribute: "class", of: sibling).union(tokenize(attribute: "id", of: sibling))
            let isChromeCluster = qualityValidator.isLikelyChromeCluster(
                text: siblingText,
                linkCount: linkElements.count,
                shortLinkCount: shortLinkCount,
                listItemCount: siblingListItemCount,
                paragraphCount: siblingParagraphCount,
                linkDensity: linkDensity(for: sibling),
                classTokens: classTokens
            )

            let shouldInclude: Bool
            if siblingIdentifier == bestIdentifier {
                shouldInclude = true
            } else {
                let siblingScore = classWeight(for: sibling) + tagWeight(for: sibling)
                shouldInclude = !isChromeCluster && (
                    siblingScore >= siblingThreshold ||
                    (siblingParagraphCount > 0 && siblingText.count > 140 && linkDensity(for: sibling) < 0.35) ||
                    (sibling.tagName().lowercased() == "p" && siblingText.count > 80)
                )
            }

            if shouldInclude, let outerHTML = try? sibling.outerHtml() {
                mergedHTML.append(outerHTML)
            }
        }

        guard !mergedHTML.isEmpty else { return nil }

        let wrapped = "<div class=\"readability-article\">\(mergedHTML.joined(separator: "\n"))</div>"
        guard let document = try? SwiftSoup.parseBodyFragment(wrapped) else { return nil }
        return try? document.select("div.readability-article").first()
    }

    private func cleanConditionally(in root: Element) {
        let candidates = (try? root.select("div, section, ul, ol, aside, nav").array()) ?? []
        for element in candidates {
            guard element.parent() != nil else { continue }

            let text = ((try? element.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let linkElements = (try? element.select("a").array()) ?? []
            let shortLinkCount = linkElements.filter {
                (((try? $0.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).count < 24
            }.count
            let paragraphCount = (try? element.select("p").size()) ?? 0
            let listItemCount = (try? element.select("li").size()) ?? 0
            let classTokens = tokenize(attribute: "class", of: element).union(tokenize(attribute: "id", of: element))

            if qualityValidator.isLikelyChromeCluster(
                text: text,
                linkCount: linkElements.count,
                shortLinkCount: shortLinkCount,
                listItemCount: listItemCount,
                paragraphCount: paragraphCount,
                linkDensity: linkDensity(for: element),
                classTokens: classTokens
            ) {
                try? element.remove()
            }
        }
    }

    // MARK: - Title Extraction

    private func extractTitle(from document: Document) -> String? {
        if let h1 = try? document.select("h1").first(),
           let text = try? h1.text(),
           !text.isEmpty {
            return text
        }

        if let title = try? document.title(), !title.isEmpty {
            return title
        }

        return nil
    }

    // MARK: - Content Block Extraction

    private func extractContentBlocks(from element: Element) -> [ContentBlock] {
        var blocks: [ContentBlock] = []

        func processElement(_ el: Element) {
            let tag = el.tagName().lowercased()

            switch tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = Int(String(tag.dropFirst())) ?? 1
                let text = (try? el.text()) ?? ""
                if !text.isEmpty {
                    blocks.append(.heading(level: level, text: AttributedString(text)))
                }

            case "p":
                let text = (try? el.text()) ?? ""
                if !text.isEmpty, !qualityValidator.isLikelyChromeText(text) {
                    blocks.append(.paragraph(AttributedString(text)))
                }

            case "blockquote":
                let raw = (try? el.html()) ?? ""
                if EmbedReplacer.isTwitterBlockquote(raw) {
                    let outer = (try? el.outerHtml()) ?? raw
                    blocks.append(.embed(html: outer, estimatedHeight: 220))
                } else {
                    let text = (try? el.text()) ?? ""
                    if !text.isEmpty, !qualityValidator.isLikelyChromeText(text) {
                        blocks.append(.blockquote(AttributedString(text)))
                    }
                }

            case "ul":
                let items: [AttributedString] = el.children()
                    .filter { $0.tagName().lowercased() == "li" }
                    .compactMap { li in
                        let text = (try? li.text()) ?? ""
                        return text.isEmpty ? nil : AttributedString(text)
                    }
                if shouldKeepList(el, items: items) {
                    blocks.append(.bulletList(items))
                }

            case "ol":
                let items: [AttributedString] = el.children()
                    .filter { $0.tagName().lowercased() == "li" }
                    .compactMap { li in
                        let text = (try? li.text()) ?? ""
                        return text.isEmpty ? nil : AttributedString(text)
                    }
                if shouldKeepList(el, items: items) {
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
                if el.parent()?.tagName().lowercased() != "p" {
                    let code = (try? el.text()) ?? ""
                    if !code.isEmpty {
                        blocks.append(.codeBlock(code))
                    }
                }

            case "img":
                if let resolved = LazyImageResolver.resolveURL(for: el),
                   let url = URL(string: resolved) {
                    let caption = try? el.attr("alt")
                    blocks.append(.image(url: url, caption: caption?.isEmpty == true ? nil : caption))
                }

            case "figure":
                for child in el.children() {
                    processElement(child)
                }

            case "table":
                var headers: [String] = []
                var rows: [[String]] = []
                if let trElements = try? el.select("tr") {
                    for tr in trElements {
                        let thCells = tr.children()
                            .filter { $0.tagName().lowercased() == "th" }
                            .compactMap { try? $0.text() }
                        if !thCells.isEmpty {
                            headers.append(contentsOf: thCells)
                        }
                        let tdCells = tr.children()
                            .filter { $0.tagName().lowercased() == "td" }
                            .compactMap { try? $0.text() }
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
                let classTokens = tokenize(attribute: "class", of: el).union(tokenize(attribute: "id", of: el))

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

            case "iframe":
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
                for child in el.children() {
                    processElement(child)
                }
            }
        }

        processElement(element)
        return blocks
    }

    private func shouldKeepList(_ element: Element, items: [AttributedString]) -> Bool {
        guard !items.isEmpty else { return false }

        let joined = items.map { String($0.characters) }.joined(separator: " ")
        let linkElements = (try? element.select("a").array()) ?? []
        let shortLinkCount = linkElements.filter {
            (((try? $0.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).count < 24
        }.count
        let classTokens = tokenize(attribute: "class", of: element).union(tokenize(attribute: "id", of: element))

        return !qualityValidator.isLikelyChromeCluster(
            text: joined,
            linkCount: linkElements.count,
            shortLinkCount: shortLinkCount,
            listItemCount: items.count,
            paragraphCount: 0,
            linkDensity: linkDensity(for: element),
            classTokens: classTokens
        )
    }
}

struct ExtractedArticle {
    let title: String?
    let content: String
    let textContent: String
    let contentBlocks: [ContentBlock]
}
