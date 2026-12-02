import Foundation

nonisolated struct ContentQualityValidator {

    private let suspiciousPhrases: [String] = [
        "x.com", "facebook", "whatsapp", "messenger", "telegram", "flipboard", "threads",
        "link kopieren", "weitere optionen zum teilen", "share this article", "share this",
        "follow us", "join the conversation", "jump to", "watch free", "watch from anywhere",
        "newsletter", "subscribe", "sign up", "you are now subscribed",
        "preferred source on google", "add us as a preferred source",
        "zur merkliste hinzufuegen", "zur merkliste hinzufügen", "artikel anhoeren",
        "artikel anhören", "e-mail", "copy link", "read next", "you may also like",
        "check out 9to5google on youtube", "add 9to5google to your google news feed",
        "affiliate links", "income earning auto affiliate links", "ftc:",
        "artikel enthalt affiliate-links", "artikel enthält affiliate-links",
        "whatsapp-kanal", "kommentar schreiben", "teile diesen artikel",
        "appgefahren auf whatsapp", "appgefahren auf telegram",
        "folge uns", "folgen:", "mehr auf",
        "you're reading 9to5", "you’re reading 9to5",
        "brought to you by", "request your extended trial",
        "got a tip for us", "meet your next investor",
        "daily email digest", "homepage feed",
        "posts from this author", "posts from this topic",
        "follow topics and authors",
        // Phase 7 — Beta-Round-1 #1: cookie-consent text leaks into the
        // body when the publisher renders the GDPR banner inside the
        // primary container. Each phrase is unique enough that legitimate
        // articles ABOUT cookies / consent won't false-positive on a
        // single hit (real coverage would need 2+ phrases together).
        "wir verwenden cookies", "wir verwenden technologien wie cookies",
        "diese website verwendet cookies", "einwilligung verwalten",
        "cookie-richtlinie", "cookie-einstellungen", "datenschutzerklärung anzeigen",
        "durch klicken auf akzeptieren", "alle akzeptieren",
        "we use cookies", "this website uses cookies", "manage cookies",
        "accept cookies", "by clicking accept", "cookie policy",
        "cookie settings", "manage your preferences",
        // App-Review Beta-Round-3 #2: TechCrunch Disrupt promo block
        // appears as bold paragraphs inside many articles, repeated
        // multiple times. Each phrase below is a distinctive marker
        // that does not appear in normal article prose.
        "techcrunch disrupt", "buy one pass", "tactical sessions",
        "founders, investors, and tech leaders",
        "your next round", "your next hire", "your next breakout",
        "register before",
        // App-Review Beta-Round-3 #3: TechRadar member-wall body
        // (signup CTA + Insider perks copy) leaks into the rendered
        // article. With paywall already detected these tip the
        // suspicious-phrases threshold and route the policy to
        // `.previewOnly` (summary fallback).
        "sign up with your email below",
        "instantly access member features",
        "exclusive insider perks",
        "techradar member",
        "unlock and manage exclusive",
        "earn an affiliate commission"
    ]

    private let suspiciousClassTokens: Set<String> = [
        "share", "sharing", "social", "newsletter", "signup", "subscribe",
        "related", "recommended", "jump", "promo", "banner", "toolbar",
        "follow", "conversation", "comments", "comment", "teaser",
        "rail", "trending", "latest", "footer", "affiliate",
        "author", "bio", "about", "community", "channel",
        "disclaimer", "badge", "visitor"
    ]

    func evaluateStructuredContent(blocks: [ContentBlock], fullText: String?) -> ExtractionConfidenceReport {
        guard !blocks.isEmpty else {
            return ExtractionConfidenceReport(
                score: 0,
                tier: .low,
                reasons: [.weakParagraphCoverage],
                metrics: .init(
                    suspiciousPhraseHits: 0,
                    suspiciousBlockCount: 0,
                    paragraphCount: 0,
                    listCount: 0,
                    totalBlockCount: 0,
                    linkDensityEstimate: 0
                )
            )
        }

        let blockTexts = blocks.map(plainText(from:)).filter { !$0.isEmpty }
        let joined = normalize(blockTexts.joined(separator: " "))
        let suspiciousBlocks = blockTexts.filter { isLikelyChromeText($0) }.count
        let suspiciousHits = suspiciousTermHits(in: joined)
        let paragraphCount = blocks.filter { block in
            switch block {
            case .paragraph, .blockquote:
                return true
            default:
                return false
            }
        }.count
        let listCount = blocks.filter { block in
            switch block {
            case .bulletList, .numberedList:
                return true
            default:
                return false
            }
        }.count

        var reasons: [ExtractionConfidenceReason] = []

        if suspiciousHits >= 2 {
            reasons.append(.suspiciousPhrases)
        }

        if suspiciousBlocks >= max(1, blockTexts.count / 2) {
            reasons.append(.chromeLikeBlocks)
        }

        if listCount > paragraphCount {
            reasons.append(.listHeavyStructure)
        }

        if paragraphCount == 0 {
            reasons.append(.weakParagraphCoverage)
        }

        if let fullText {
            let normalizedFullText = normalize(fullText)
            if !normalizedFullText.isEmpty, joined.count > normalizedFullText.count * 2 {
                reasons.append(.fullTextMismatch)
            }
        }

        let score = max(0, 1.0 - Double(reasons.count) * 0.25)
        let tier: ExtractionConfidenceTier
        if reasons.contains(.weakParagraphCoverage) && reasons.contains(.listHeavyStructure) {
            tier = .low
        } else if blocks.count <= 1 && reasons.contains(.suspiciousPhrases) {
            tier = .medium
        } else if score >= 0.75 {
            tier = .high
        } else if score >= 0.45 {
            tier = .medium
        } else {
            tier = .low
        }

        return ExtractionConfidenceReport(
            score: score,
            tier: tier,
            reasons: reasons,
            metrics: .init(
                suspiciousPhraseHits: suspiciousHits,
                suspiciousBlockCount: suspiciousBlocks,
                paragraphCount: paragraphCount,
                listCount: listCount,
                totalBlockCount: blocks.count,
                linkDensityEstimate: 0
            )
        )
    }

    func shouldPreferStructuredContent(blocks: [ContentBlock], fullText: String?) -> Bool {
        let report = evaluateStructuredContent(blocks: blocks, fullText: fullText)
        guard report.metrics.totalBlockCount > 0 else { return false }
        let blockTexts = blocks.map(plainText(from:)).filter { !$0.isEmpty }
        let joined = normalize(blockTexts.joined(separator: " "))
        guard joined.count >= 120 else { return false }

        if report.metrics.suspiciousPhraseHits >= 6 {
            return false
        }

        if report.metrics.suspiciousBlockCount >= max(2, blockTexts.count / 2) {
            return false
        }

        if report.metrics.listCount > report.metrics.paragraphCount + 2 && report.metrics.suspiciousPhraseHits >= 2 {
            return false
        }

        if report.metrics.paragraphCount == 0 && report.metrics.listCount >= 2 && report.metrics.suspiciousPhraseHits >= 2 {
            return false
        }

        if let fullText {
            let normalizedFullText = normalize(fullText)
            if report.metrics.suspiciousPhraseHits >= 3 && suspiciousTermHits(in: normalizedFullText) == 0 {
                return false
            }

            if joined.count > normalizedFullText.count * 2 && report.metrics.suspiciousPhraseHits >= 2 {
                return false
            }
        }

        return report.tier != .low
    }

    func suspiciousTermHits(in text: String) -> Int {
        let normalized = normalize(text)
        return suspiciousPhrases.reduce(into: 0) { partialResult, phrase in
            if normalized.contains(phrase) {
                partialResult += 1
            }
        }
    }

    func isLikelyChromeText(_ text: String) -> Bool {
        let normalized = normalize(text)
        let hits = suspiciousTermHits(in: normalized)

        if normalized.isEmpty {
            return false
        }

        if hits >= 3 {
            return true
        }

        if hits >= 2 && normalized.count < 260 {
            return true
        }

        if normalized.contains("jump to") {
            return true
        }

        if normalized.contains("follow us") || normalized.contains("join the conversation") {
            return true
        }

        if normalized.contains("daily email digest") && normalized.contains("homepage feed") {
            return true
        }

        if occurrenceCount(of: "posts from this", in: normalized) >= 2 {
            return true
        }

        if normalized.range(of: #"^follow\s+[a-z0-9.'_-]+\s*:"#, options: .regularExpression) != nil {
            return true
        }

        if normalized.contains("meet your next investor") {
            return true
        }

        if normalized.contains("your next round") &&
            normalized.contains("your next hire") &&
            normalized.contains("register now") {
            return true
        }

        return false
    }

    private func occurrenceCount(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }

        var count = 0
        var searchRange = haystack.startIndex..<haystack.endIndex

        while let range = haystack.range(of: needle, range: searchRange) {
            count += 1
            searchRange = range.upperBound..<haystack.endIndex
        }

        return count
    }

    func isLikelyChromeCluster(
        text: String,
        linkCount: Int,
        shortLinkCount: Int,
        listItemCount: Int,
        paragraphCount: Int,
        linkDensity: Double,
        classTokens: Set<String>
    ) -> Bool {
        let normalized = normalize(text)
        let suspiciousHits = suspiciousTermHits(in: normalized)
        let tokenHits = !classTokens.isDisjoint(with: suspiciousClassTokens)

        if tokenHits && (listItemCount >= 3 || linkCount >= 3) {
            return true
        }

        if suspiciousHits >= 2 && (linkCount >= 3 || shortLinkCount >= 3 || listItemCount >= 4) {
            return true
        }

        if suspiciousHits >= 1 && linkDensity > 0.45 && shortLinkCount >= 3 {
            return true
        }

        if paragraphCount == 0 && listItemCount >= 5 && linkDensity > 0.30 && shortLinkCount >= 4 {
            return true
        }

        if normalized.count < 500 && isLikelyChromeText(normalized) {
            return true
        }

        return false
    }

    func shouldKeepTable(
        headers: [String],
        rows: [[String]],
        linkCount: Int,
        shortLinkCount: Int,
        linkDensity: Double,
        classTokens: Set<String>
    ) -> Bool {
        let flattenedRows = rows.flatMap { $0 }
        let text = (headers + flattenedRows).joined(separator: " ")
        let maxColumns = max(headers.count, rows.map(\.count).max() ?? 0)
        let averageCellLength = flattenedRows.isEmpty
            ? 0
            : flattenedRows.map(\.count).reduce(0, +) / flattenedRows.count

        if isLikelyChromeCluster(
            text: text,
            linkCount: linkCount,
            shortLinkCount: shortLinkCount,
            listItemCount: rows.count,
            paragraphCount: 0,
            linkDensity: linkDensity,
            classTokens: classTokens
        ) {
            return false
        }

        if headers.isEmpty && maxColumns <= 1 && rows.count >= 3 {
            return false
        }

        if headers.isEmpty && maxColumns <= 2 && rows.count >= 4 && linkCount >= rows.count {
            return false
        }

        if averageCellLength > 0 && averageCellLength < 80 && rows.count >= 4 && shortLinkCount >= 3 {
            return false
        }

        if headers.isEmpty && maxColumns <= 2 && rows.count >= 3 && linkCount >= max(2, rows.count / 2) {
            return false
        }

        if headers.isEmpty && maxColumns <= 2 && rows.count >= 3 && averageCellLength > 0 && averageCellLength < 40 {
            return false
        }

        if maxColumns <= 2 && rows.count >= 3 && linkDensity > 0.20 && shortLinkCount >= max(3, rows.count) {
            return false
        }

        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func plainText(from block: ContentBlock) -> String {
        switch block {
        case .paragraph(let text), .blockquote(let text):
            return String(text.characters)
        case .heading(_, let text):
            return String(text.characters)
        case .bulletList(let items), .numberedList(let items):
            return items.map { String($0.characters) }.joined(separator: " ")
        case .image(_, let caption):
            return caption ?? ""
        case .codeBlock(let code):
            return code
        case .table(let headers, let rows):
            return headers.joined(separator: " ") + " " + rows.flatMap { $0 }.joined(separator: " ")
        case .embed(let html, _):
            return html
        case .video(let url, _):
            return url.absoluteString
        case .horizontalRule:
            return ""
        }
    }

    private func normalize(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
