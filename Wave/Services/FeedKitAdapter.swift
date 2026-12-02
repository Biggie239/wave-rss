import Foundation
import FeedKit

/// Bridges FeedKit's typed feed objects (RSS / Atom / JSON Feed) to Wave's
/// existing `RSSFeedData` / `ArticleData` types. `RSSParser.parse(data:feedURL:)`
/// delegates here; it is the only feed parser.
nonisolated struct FeedKitAdapter: Sendable {
    /// XML documents are routed by their actual root element. FeedKit's own
    /// detection only reads the first 128 bytes as text: it missed Atom
    /// feeds behind a long stylesheet instruction (The Atlantic), does not
    /// know RSS 1.0 (Slashdot, Deutsche Welle), and took a web page with
    /// tag-like text in a leading comment for an empty feed, which kept
    /// autodiscovery from running. Everything that is not XML (JSON Feed)
    /// still goes through FeedKit's detection.
    func parse(data: Data, feedURL: URL) throws -> RSSFeedData {
        // Some servers (Dezeen) send blank lines before the XML declaration,
        // which the XML parser refuses.
        let data = Self.droppingLeadingWhitespace(data)
        do {
            guard let root = XMLRootElement.find(in: data) else {
                return try map(Feed(data: data), feedURL: feedURL)
            }
            switch (root.localName, root.namespaceURI) {
            case ("RDF", RDFFeedParser.Namespace.rdf):
                return try RDFFeedParser.parse(data: data, feedURL: feedURL)
            case ("rss", _):
                return RSSMapper.map(try Self.decodingLeniently(data, repair: Self.repairingRSS) { try FeedKit.RSSFeed(data: $0) }, sourceURL: feedURL)
            case ("feed", _):
                return AtomMapper.map(try Self.decodingLeniently(data, repair: FeedDateRepair.repairing) { try FeedKit.AtomFeed(data: $0) }, sourceURL: feedURL)
            default:
                throw RSSError.parsingFailed
            }
        } catch {
            throw RSSError.parsingFailed
        }
    }

    /// FeedKit refuses a whole document over one element it cannot read.
    /// Retry once with the document repaired; the original error stands if
    /// that fails too.
    private static func decodingLeniently<Decoded>(_ data: Data, repair: (Data) -> Data?, decode: (Data) throws -> Decoded) throws -> Decoded {
        do {
            return try decode(data)
        } catch {
            guard let repaired = repair(data) else { throw error }
            return try decode(repaired)
        }
    }

    /// One feed can need both repairs. `nil` when neither changed anything.
    private static func repairingRSS(_ data: Data) -> Data? {
        let repairedText = FeedTextRepair.repairing(data)
        return FeedDateRepair.repairing(repairedText ?? data) ?? repairedText
    }

    static func droppingLeadingWhitespace(_ data: Data) -> Data {
        let whitespace: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
        guard let first = data.first, whitespace.contains(first) else { return data }
        return Data(data.drop { whitespace.contains($0) })
    }

    private func map(_ feed: Feed, feedURL: URL) -> RSSFeedData {
        switch feed {
        case .rss(let rss):
            return RSSMapper.map(rss, sourceURL: feedURL)
        case .atom(let atom):
            return AtomMapper.map(atom, sourceURL: feedURL)
        case .json(let json):
            return JSONFeedMapper.map(json, sourceURL: feedURL)
        }
    }
}

/// The document's actual first element, found by the XML parser itself so
/// tag-like text in comments, processing instructions or the doctype cannot
/// be mistaken for it.
nonisolated struct XMLRootElement: Equatable, Sendable {
    let localName: String
    let namespaceURI: String

    static func find(in data: Data) -> XMLRootElement? {
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        let delegate = Delegate()
        parser.delegate = delegate
        return withExtendedLifetime(delegate) {
            // Stops at the first element; validating the rest of the
            // document is the job of the parser that is called next.
            parser.parse()
            return delegate.root
        }
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var root: XMLRootElement?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            root = XMLRootElement(localName: elementName, namespaceURI: namespaceURI ?? "")
            parser.abortParsing()
        }
    }
}
