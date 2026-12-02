import Foundation

/// Second chance for RSS feeds FeedKit rejects over a small flaw (B-055).
/// A text element with an attribute and no text fails the whole document, for
/// example El HuffPost's empty `<description type="html">`. RSS gives these
/// elements no attributes, so removing them loses nothing. Stray text behind
/// `</rss>`, like ScienceDaily's left-over `-->`, goes as well. Atom must not
/// come through here: its `type` and `href` attributes carry meaning.
nonisolated enum FeedTextRepair {
    /// `nil` when there is nothing to repair or the document is not UTF-8.
    static func repairing(_ data: Data) -> Data? {
        guard let xml = String(data: data, encoding: .utf8) else { return nil }

        let protected = xml.ranges(of: protectedSection)
        let occurrences = xml.matches(of: attributedTextElement).filter { match in
            let isSelfClosing = !match.output.selfClosing.isEmpty
            return !(match.output.name == "link" && isSelfClosing)
                && !protected.contains { $0.contains(match.range.lowerBound) }
        }

        var repaired = xml
        for occurrence in occurrences.reversed() {
            let (name, selfClosing) = (occurrence.output.name, occurrence.output.selfClosing)
            repaired.replaceSubrange(occurrence.range, with: "<\(name)\(selfClosing)>")
        }

        let protectedAfterRepair = repaired.ranges(of: protectedSection)
        let documentEnd = repaired.ranges(of: "</rss>").last { end in
            !protectedAfterRepair.contains { $0.contains(end.lowerBound) }
        }
        if let documentEnd {
            repaired.removeSubrange(documentEnd.upperBound...)
        }
        return repaired == xml ? nil : Data(repaired.utf8)
    }

    /// Attribute values are matched whole, they may contain `>`. A self-closing
    /// `link` stays untouched: that is an Atom link embedded through a default
    /// namespace, not text.
    private static let attributedTextElement = #/<(?<name>title|description|link)(?:\s+[^\s=>\/]+\s*=\s*(?:"[^"]*"|'[^']*'))+\s*(?<selfClosing>\/?)>/#
    /// CDATA sections and comments hold content, not markup.
    private static let protectedSection = #/<!\[CDATA\[[\s\S]*?\]\]>|<!--[\s\S]*?-->/#
}
