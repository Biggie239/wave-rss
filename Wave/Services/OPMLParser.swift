import Foundation

struct OPMLFeedData {
    var title: String
    var url: URL
    var folderName: String?
}

class OPMLParser: NSObject, XMLParserDelegate {
    private var feeds: [OPMLFeedData] = []
    private var folderStack: [String] = [] // Stack to handle nested folders
    private var isFeedOutline: [Bool] = [] // Track if each outline level is a feed

    func parse(data: Data) throws -> [OPMLFeedData] {
        // Reset all state for a fresh parse
        feeds = []
        folderStack = []
        isFeedOutline = []

        let parser = XMLParser(data: data)
        parser.delegate = self

        guard parser.parse() else {
            throw RSSError.parsingFailed
        }

        return feeds
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        guard elementName == "outline" else { return }

        // Check if this outline has xmlUrl - if so, it's a feed
        if let xmlUrl = attributeDict["xmlUrl"], let url = URL(string: xmlUrl) {
            // This is a feed (has xmlUrl attribute)
            let title = attributeDict["title"] ?? attributeDict["text"] ?? "Untitled Feed"
            let currentFolder = folderStack.isEmpty ? nil : folderStack.last
            let feed = OPMLFeedData(title: title, url: url, folderName: currentFolder)
            feeds.append(feed)
            isFeedOutline.append(true)
        } else if let text = attributeDict["text"] ?? attributeDict["title"], !text.isEmpty {
            // This is a folder (no xmlUrl attribute, but has text/title)
            folderStack.append(text)
            isFeedOutline.append(false)
        } else {
            // Empty outline element, treat as structural element (not a folder)
            isFeedOutline.append(false)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard elementName == "outline" else { return }
        guard !isFeedOutline.isEmpty else { return }

        let wasFeed = isFeedOutline.removeLast()

        // Only pop from folder stack if this was a folder outline (not a feed)
        if !wasFeed && !folderStack.isEmpty {
            folderStack.removeLast()
        }
    }
}
