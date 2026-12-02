import Foundation

/// Second chance for feeds FeedKit rejects because of a date it cannot read
/// (B-036). FeedKit fails the whole document on one bad date, for example
/// Sky Sports' `Sun, 11 Oct 2026 12:25:00 BST`. Dates this type understands
/// are rewritten to a form FeedKit accepts; the rest are removed, so the
/// article falls back to the fetch time instead of the feed being refused.
nonisolated enum FeedDateRepair {
    /// `nil` when there is nothing to repair, the document is not UTF-8 or
    /// not well-formed, or its date fields cannot be located reliably.
    ///
    /// The XML parser decides what is a date field and what its text is
    /// (CDATA, entities, attributes); the source text is only used to cut
    /// those elements out. Both views must list the same elements in the
    /// same order, otherwise nothing is touched. Article content that
    /// merely looks like a date element is never rewritten.
    static func repairing(_ data: Data) -> Data? {
        guard let xml = String(data: data, encoding: .utf8),
              let fields = DateFieldCollector.fields(in: data) else { return nil }

        let protected = xml.ranges(of: protectedSection)
        let occurrences = xml.matches(of: dateElement).filter { match in
            !protected.contains { $0.contains(match.range.lowerBound) }
        }
        guard occurrences.count == fields.count,
              zip(occurrences, fields).allSatisfy({ String($0.output.name) == $1.name }) else { return nil }

        var repaired = xml
        for (occurrence, field) in zip(occurrences, fields).reversed() where field.isFeedDate {
            let name = field.name
            let attributes = occurrence.output.attributes.map(String.init) ?? ""
            let replacement = parse(field.text).map { "<\(name)\(attributes)>\(canonical($0, forElement: name))</\(name)>" } ?? ""
            repaired.replaceSubrange(occurrence.range, with: replacement)
        }
        return repaired == xml ? nil : Data(repaired.utf8)
    }

    /// Accepts the RFC 822 and ISO 8601 shapes feeds use, including
    /// time-zone abbreviations `DateFormatter` does not know.
    static func parse(_ string: String) -> Date? {
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = text.firstMatch(of: trailingZone), let offset = zoneOffsets[String(match.output.zone)] {
            text.replaceSubrange(match.range, with: " \(offset)")
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in rfc822Formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return RDFFeedParser.parseDate(text)
    }

    fileprivate static let dateElementNames: Set<String> = ["pubDate", "lastBuildDate", "dc:date", "updated", "published"]
    /// Full paths from the root under which those names are the feed's own
    /// dates. The parent's name alone is not enough: an Atom entry may embed
    /// a whole feed document as its content.
    fileprivate static let dateFieldPaths: Set<[String]> = [
        ["rss", "channel"], ["rss", "channel", "item"],
        ["feed"], ["feed", "entry"], ["feed", "entry", "source"]
    ]

    private static let dateElement = #/<(?<name>pubDate|lastBuildDate|dc:date|updated|published)(?<attributes>\s[^>]*?)?(?:/>|>[\s\S]*?</\k<name>\s*>)/#
    /// CDATA sections and comments hold content, not markup.
    private static let protectedSection = #/<!\[CDATA\[[\s\S]*?\]\]>|<!--[\s\S]*?-->/#
    private static let trailingZone = #/\s(?<zone>[A-Z]{2,5})$/#

    private static let rfc822Formats = [
        "EEE, d MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm Z",
        "d MMM yyyy HH:mm:ss Z",
        "d MMM yyyy HH:mm Z"
    ]

    /// Abbreviations as feeds use them. Ambiguous ones follow the reading
    /// that is common in news feeds (BST = British Summer Time).
    private static let zoneOffsets: [String: String] = [
        "UT": "+0000", "UTC": "+0000", "GMT": "+0000", "WET": "+0000",
        "BST": "+0100", "WEST": "+0100", "CET": "+0100", "MEZ": "+0100",
        "CEST": "+0200", "MESZ": "+0200", "EET": "+0200", "EEST": "+0300", "MSK": "+0300",
        "EST": "-0500", "EDT": "-0400", "CST": "-0600", "CDT": "-0500",
        "MST": "-0700", "MDT": "-0600", "PST": "-0800", "PDT": "-0700",
        "JST": "+0900", "KST": "+0900", "HKT": "+0800", "SGT": "+0800",
        "AEST": "+1000", "AEDT": "+1100", "NZST": "+1200", "NZDT": "+1300"
    ]

    private static func canonical(_ date: Date, forElement name: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let isRFC822 = name == "pubDate" || name == "lastBuildDate"
        formatter.dateFormat = isRFC822 ? "EEE, dd MMM yyyy HH:mm:ss 'GMT'" : "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter.string(from: date)
    }
}

/// Lists every element with a date-field name in document order, with its
/// decoded text and whether it sits where a feed keeps its own dates.
private nonisolated final class DateFieldCollector: NSObject, XMLParserDelegate {
    struct Field {
        let name: String
        let isFeedDate: Bool
        var text = ""
    }

    private var fields: [Field] = []
    private var path: [String] = []
    /// Index of the date field being read and the depth it opened at.
    private var open: (index: Int, depth: Int)?

    static func fields(in data: Data) -> [Field]? {
        let parser = XMLParser(data: data)
        let collector = DateFieldCollector()
        parser.delegate = collector
        return withExtendedLifetime(collector) {
            parser.parse() ? collector.fields : nil
        }
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if FeedDateRepair.dateElementNames.contains(elementName) {
            let isFeedDate = open == nil && FeedDateRepair.dateFieldPaths.contains(path)
            fields.append(Field(name: elementName, isFeedDate: isFeedDate))
            if open == nil { open = (fields.count - 1, path.count) }
        }
        path.append(elementName)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if let open { fields[open.index].text += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let open { fields[open.index].text += String(decoding: CDATABlock, as: UTF8.self) }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        path.removeLast()
        if let open, open.depth == path.count { self.open = nil }
    }
}
