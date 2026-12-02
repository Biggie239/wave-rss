import Foundation

struct OPMLExporter {
    func generateOPML(feeds: [RSSFeed], folders: [Folder]) -> String {
        var opml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        opml += "<opml version=\"2.0\">\n"
        opml += "  <head>\n"
        opml += "    <title>Wave Reader Feeds</title>\n"
        opml += "    <dateCreated>\(ISO8601DateFormatter().string(from: Date()))</dateCreated>\n"
        opml += "  </head>\n"
        opml += "  <body>\n"

        // Group feeds by folder
        for folder in folders.sorted(by: { $0.sortOrder < $1.sortOrder }) {
            guard let folderFeeds = folder.feeds, !folderFeeds.isEmpty else { continue }

            opml += "    <outline text=\"\(escapeXML(folder.name))\" title=\"\(escapeXML(folder.name))\">\n"

            for feed in folderFeeds.sorted(by: { $0.sortOrder < $1.sortOrder }) {
                opml += "      <outline type=\"rss\" text=\"\(escapeXML(feed.title))\" title=\"\(escapeXML(feed.title))\" xmlUrl=\"\(feed.url.absoluteString)\""
                if let siteURL = feed.siteURL {
                    opml += " htmlUrl=\"\(siteURL.absoluteString)\""
                }
                opml += "/>\n"
            }

            opml += "    </outline>\n"
        }

        // Add feeds without folder
        let feedsWithoutFolder = feeds.filter { $0.folder == nil }.sorted(by: { $0.sortOrder < $1.sortOrder })
        for feed in feedsWithoutFolder {
            opml += "    <outline type=\"rss\" text=\"\(escapeXML(feed.title))\" title=\"\(escapeXML(feed.title))\" xmlUrl=\"\(feed.url.absoluteString)\""
            if let siteURL = feed.siteURL {
                opml += " htmlUrl=\"\(siteURL.absoluteString)\""
            }
            opml += "/>\n"
        }

        opml += "  </body>\n"
        opml += "</opml>"

        return opml
    }

    func exportToFile(opml: String) -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateString = formatter.string(from: Date())
        let filename = "WaveReader-Feeds-\(dateString).opml"

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        do {
            try opml.write(to: tempURL, atomically: true, encoding: .utf8)
            // Verify file exists
            guard FileManager.default.fileExists(atPath: tempURL.path) else { return nil }
            return tempURL
        } catch {
            return nil
        }
    }

    private func escapeXML(_ string: String) -> String {
        return string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
