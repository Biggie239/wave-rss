import Foundation

/// Reads RSS 1.0 (RDF) feeds such as Slashdot, Deutsche Welle or Nature.
/// FeedKit only knows RSS 2.0, Atom and JSON Feed, so `FeedKitAdapter`
/// routes documents with an `<rdf:RDF>` root here.
nonisolated enum RDFFeedParser {
    /// Elements are matched by namespace, not by prefix: `rss:item` and
    /// `item` are the same element when both resolve to RSS 1.0.
    enum Namespace {
        static let rdf = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"
        static let rss = "http://purl.org/rss/1.0/"
        static let dublinCore = "http://purl.org/dc/elements/1.1/"
        static let content = "http://purl.org/rss/1.0/modules/content/"
    }

    static func parse(data: Data, feedURL: URL) throws -> RSSFeedData {
        let xmlParser = XMLParser(data: data)
        xmlParser.shouldProcessNamespaces = true
        let delegate = RDFParserDelegate()
        xmlParser.delegate = delegate

        return try withExtendedLifetime(delegate) {
            // An RDF document without an RSS channel is not a feed.
            guard xmlParser.parse(), delegate.sawChannel else {
                throw RSSError.parsingFailed
            }
            return delegate.makeFeedData()
        }
    }

    /// `dc:date` is ISO 8601; Nature ships the date without a time.
    static func parseDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime, .withFractionalSeconds],
            [.withInternetDateTime],
            [.withFullDate]
        ] {
            formatter.formatOptions = options
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }
}

private nonisolated final class RDFParserDelegate: NSObject, XMLParserDelegate {
    private struct Item {
        var about = ""
        var title = ""
        var link = ""
        var description = ""
        var contentEncoded = ""
        var creator = ""
        var date = ""
    }

    private struct Name: Equatable {
        let namespace: String
        let local: String

        static func rss(_ local: String) -> Name {
            Name(namespace: RDFFeedParser.Namespace.rss, local: local)
        }
    }

    private(set) var sawChannel = false
    private var path: [Name] = []
    private var text = ""
    private var channelTitle = ""
    private var channelDescription = ""
    private var channelLink = ""
    private var imageURL = ""
    private var current = Item()
    private var items: [Item] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = Name(namespace: namespaceURI ?? "", local: elementName)
        path.append(name)
        text = ""
        if name == .rss("channel") {
            sawChannel = true
        } else if name == .rss("item") {
            // Attribute names stay qualified; accept any prefix for rdf:about.
            let about = attributeDict.first { $0.key == "about" || $0.key.hasSuffix(":about") }?.value
            current = Item(about: about ?? "")
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        defer {
            path.removeLast()
            text = ""
        }
        guard let name = path.last else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if name == .rss("item") {
            items.append(current)
            return
        }

        // Only direct children count: <image> and <textinput> carry their
        // own <title> and <link>.
        switch path.dropLast().last {
        case .rss("channel"):
            switch name {
            case .rss("title"): channelTitle = value
            case .rss("description"): channelDescription = value
            case .rss("link"): channelLink = value
            default: break
            }
        case .rss("image"):
            if name == .rss("url") { imageURL = value }
        case .rss("item"):
            switch name {
            case .rss("title"): current.title = value
            case .rss("link"): current.link = value
            case .rss("description"): current.description = value
            case Name(namespace: RDFFeedParser.Namespace.content, local: "encoded"): current.contentEncoded = value
            case Name(namespace: RDFFeedParser.Namespace.dublinCore, local: "creator"): current.creator = value
            case Name(namespace: RDFFeedParser.Namespace.dublinCore, local: "date"): current.date = value
            default: break
            }
        default:
            break
        }
    }

    func makeFeedData() -> RSSFeedData {
        // Same two-pass image selection as `RSSMapper`: collect every item's
        // candidates first so recurring banners can be told apart.
        let candidateLists = items.map { item in
            [item.contentEncoded, item.description]
                .filter { !$0.isEmpty }
                .flatMap { HTMLStripper.extractAllImageURLs(from: $0) }
        }
        let boilerplate = FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: candidateLists)

        let articles = zip(items, candidateLists).compactMap { item, candidates -> ArticleData? in
            let linkString = item.link.isEmpty ? item.about : item.link
            guard !item.title.isEmpty, let url = URL(string: linkString) else { return nil }

            let body = item.description.isEmpty ? item.contentEncoded : item.description
            return ArticleData(
                guid: item.about.isEmpty ? linkString : item.about,
                title: HTMLStripper.decodeHTMLEntities(item.title),
                author: item.creator.isEmpty ? nil : item.creator,
                publishedAt: RDFFeedParser.parseDate(item.date) ?? Date(),
                url: url,
                summary: body.isEmpty ? nil : HTMLStripper.stripHTML(body),
                contentEncoded: item.contentEncoded.isEmpty ? nil : item.contentEncoded,
                imageURL: FeedBoilerplateImageFilter.pick(from: candidates, boilerplate: boilerplate)
            )
        }

        return RSSFeedData(
            title: channelTitle.isEmpty ? "Untitled Feed" : HTMLStripper.decodeHTMLEntities(channelTitle),
            description: channelDescription.isEmpty ? nil : channelDescription,
            siteURL: URL(string: channelLink),
            iconURL: URL(string: imageURL),
            articles: articles
        )
    }
}
