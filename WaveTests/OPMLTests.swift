import Testing
import Foundation
import SwiftData
@testable import Wave

// MARK: - OPML Parser Tests

@MainActor
struct OPMLParserTests {
    private var parser: OPMLParser { OPMLParser() }

    @Test func parseFlatFeedList() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>My Feeds</title></head>
          <body>
            <outline type="rss" text="Feed One" title="Feed One" xmlUrl="https://example.com/feed1.xml"/>
            <outline type="rss" text="Feed Two" title="Feed Two" xmlUrl="https://example.com/feed2.xml"/>
          </body>
        </opml>
        """
        let data = Data(xml.utf8)

        let feeds = try parser.parse(data: data)

        #expect(feeds.count == 2)
        #expect(feeds[0].title == "Feed One")
        #expect(feeds[0].url == URL(string: "https://example.com/feed1.xml"))
        #expect(feeds[0].folderName == nil)
        #expect(feeds[1].title == "Feed Two")
        #expect(feeds[1].folderName == nil)
    }

    @Test func parseFeedsWithFolders() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>Organized</title></head>
          <body>
            <outline text="Tech">
              <outline type="rss" text="TechCrunch" xmlUrl="https://techcrunch.com/feed"/>
              <outline type="rss" text="The Verge" xmlUrl="https://theverge.com/feed"/>
            </outline>
            <outline type="rss" text="Orphan Feed" xmlUrl="https://example.com/orphan"/>
          </body>
        </opml>
        """
        let data = Data(xml.utf8)

        let feeds = try parser.parse(data: data)

        #expect(feeds.count == 3)
        #expect(feeds[0].title == "TechCrunch")
        #expect(feeds[0].folderName == "Tech")
        #expect(feeds[1].title == "The Verge")
        #expect(feeds[1].folderName == "Tech")
        #expect(feeds[2].title == "Orphan Feed")
        #expect(feeds[2].folderName == nil)
    }

    @Test func parseNestedFolders() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <body>
            <outline text="News">
              <outline text="German">
                <outline type="rss" text="Tagesschau" xmlUrl="https://tagesschau.de/rss"/>
              </outline>
            </outline>
          </body>
        </opml>
        """
        let data = Data(xml.utf8)

        let feeds = try parser.parse(data: data)

        #expect(feeds.count == 1)
        // Nested folder: takes innermost folder name
        #expect(feeds[0].title == "Tagesschau")
        #expect(feeds[0].folderName == "German")
    }

    @Test func parseTitleFallbackToText() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <body>
            <outline type="rss" text="Text Only" xmlUrl="https://example.com/feed"/>
          </body>
        </opml>
        """
        let data = Data(xml.utf8)

        let feeds = try parser.parse(data: data)

        #expect(feeds.count == 1)
        #expect(feeds[0].title == "Text Only")
    }

    @Test func parseTitlePreferredOverText() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <body>
            <outline type="rss" text="Short Name" title="Full Title Name" xmlUrl="https://example.com/feed"/>
          </body>
        </opml>
        """
        let data = Data(xml.utf8)

        let feeds = try parser.parse(data: data)

        #expect(feeds.count == 1)
        #expect(feeds[0].title == "Full Title Name")
    }

    @Test func parseEmptyOPML() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>Empty</title></head>
          <body/>
        </opml>
        """
        let data = Data(xml.utf8)

        let feeds = try parser.parse(data: data)

        #expect(feeds.count == 0)
    }

    @Test func parseMalformedXMLThrows() {
        let xml = "<<< not valid xml >>>"
        let data = Data(xml.utf8)

        #expect(throws: RSSError.self) {
            try parser.parse(data: data)
        }
    }

    @Test func parseMultipleCallsResetState() throws {
        let xml1 = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <body>
            <outline type="rss" text="First" xmlUrl="https://example.com/1"/>
            <outline type="rss" text="Second" xmlUrl="https://example.com/2"/>
          </body>
        </opml>
        """

        let xml2 = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <body>
            <outline type="rss" text="Only One" xmlUrl="https://example.com/only"/>
          </body>
        </opml>
        """

        let feeds1 = try parser.parse(data: Data(xml1.utf8))
        let feeds2 = try parser.parse(data: Data(xml2.utf8))

        #expect(feeds1.count == 2)
        #expect(feeds2.count == 1)
        #expect(feeds2[0].title == "Only One")
    }

    @Test func parseFeedWithoutXmlUrlSkipped() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <body>
            <outline type="rss" text="No URL"/>
            <outline type="rss" text="Good" xmlUrl="https://example.com/feed"/>
          </body>
        </opml>
        """
        let data = Data(xml.utf8)

        let feeds = try parser.parse(data: data)

        // Outline without xmlUrl treated as folder/structural, not feed
        #expect(feeds.count == 1)
        #expect(feeds[0].title == "Good")
    }
}

// MARK: - OPML Exporter Tests

@MainActor
struct OPMLExporterTests {
    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let modelContainer = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(modelContainer)
    }

    @Test func exportSingleFeed() throws {
        let modelContext = try makeModelContext()
        let feed = RSSFeed(title: "Test Feed", url: URL(string: "https://example.com/feed.xml")!)
        modelContext.insert(feed)
        try modelContext.save()

        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [feed], folders: [])

        #expect(opml.contains("<?xml version=\"1.0\""))
        #expect(opml.contains("<opml version=\"2.0\">"))
        #expect(opml.contains("Wave Reader Feeds"))
        #expect(opml.contains("xmlUrl=\"https://example.com/feed.xml\""))
        #expect(opml.contains("text=\"Test Feed\""))
        #expect(opml.contains("</opml>"))
    }

    @Test func exportFeedsInFolders() throws {
        let modelContext = try makeModelContext()
        let folder = Folder(name: "Tech")
        folder.sortOrder = 0
        modelContext.insert(folder)

        let feed = RSSFeed(title: "TechCrunch", url: URL(string: "https://techcrunch.com/feed")!, folder: folder)
        feed.sortOrder = 0
        modelContext.insert(feed)
        try modelContext.save()

        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [feed], folders: [folder])

        #expect(opml.contains("text=\"Tech\""))
        #expect(opml.contains("xmlUrl=\"https://techcrunch.com/feed\""))
    }

    @Test func exportXMLEscaping() throws {
        let modelContext = try makeModelContext()
        let feed = RSSFeed(title: "Tom & Jerry's \"News\"", url: URL(string: "https://example.com/feed")!)
        modelContext.insert(feed)
        try modelContext.save()

        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [feed], folders: [])

        #expect(opml.contains("Tom &amp; Jerry&apos;s &quot;News&quot;"))
        #expect(opml.contains("Tom & Jerry") == false)
    }

    @Test func exportEmptyFolderSkipped() throws {
        let modelContext = try makeModelContext()
        let folder = Folder(name: "Empty Folder")
        modelContext.insert(folder)
        try modelContext.save()

        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [], folders: [folder])

        #expect(opml.contains("Empty Folder") == false)
    }

    @Test func exportOrphanFeeds() throws {
        let modelContext = try makeModelContext()
        let folder = Folder(name: "Tech")
        modelContext.insert(folder)

        let orphan = RSSFeed(title: "Orphan", url: URL(string: "https://example.com/orphan")!)
        modelContext.insert(orphan)

        let inFolder = RSSFeed(title: "In Folder", url: URL(string: "https://example.com/infolder")!, folder: folder)
        inFolder.sortOrder = 0
        modelContext.insert(inFolder)
        try modelContext.save()

        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [orphan, inFolder], folders: [folder])

        // Both feeds should be present
        #expect(opml.contains("Orphan"))
        #expect(opml.contains("In Folder"))
    }

    @Test func exportHtmlUrl() throws {
        let modelContext = try makeModelContext()
        let feed = RSSFeed(
            title: "With Site",
            url: URL(string: "https://example.com/feed")!,
            siteURL: URL(string: "https://example.com")
        )
        modelContext.insert(feed)
        try modelContext.save()

        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [feed], folders: [])

        #expect(opml.contains("htmlUrl=\"https://example.com\""))
    }

    @Test func exportFileCreation() throws {
        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [], folders: [])

        let url = exporter.exportToFile(opml: opml)

        #expect(url != nil)
        if let url = url {
            #expect(FileManager.default.fileExists(atPath: url.path))
            #expect(url.lastPathComponent.hasPrefix("WaveReader-Feeds-"))
            #expect(url.lastPathComponent.hasSuffix(".opml"))
            // Cleanup
            try? FileManager.default.removeItem(at: url)
        }
    }

    @Test func exportFileContainsOPMLHeader() throws {
        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [], folders: [])

        guard let url = exporter.exportToFile(opml: opml) else {
            Issue.record("Expected export URL")
            return
        }

        defer { try? FileManager.default.removeItem(at: url) }

        let data = try Data(contentsOf: url)
        let content = String(decoding: data, as: UTF8.self)

        #expect(content.isEmpty == false)
        #expect(content.contains("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"))
        #expect(content.contains("<opml version=\"2.0\">"))
    }

    @Test func roundTrip() throws {
        let modelContext = try makeModelContext()
        // Create feeds
        let folder = Folder(name: "News")
        folder.sortOrder = 0
        modelContext.insert(folder)

        let feed1 = RSSFeed(title: "BBC", url: URL(string: "https://bbc.com/feed")!, folder: folder)
        feed1.sortOrder = 0
        modelContext.insert(feed1)

        let feed2 = RSSFeed(title: "CNN", url: URL(string: "https://cnn.com/feed")!)
        feed2.sortOrder = 1
        modelContext.insert(feed2)
        try modelContext.save()

        // Export
        let exporter = OPMLExporter()
        let opml = exporter.generateOPML(feeds: [feed1, feed2], folders: [folder])

        // Parse back
        let parser = OPMLParser()
        let parsed = try parser.parse(data: Data(opml.utf8))

        #expect(parsed.count == 2)

        // Find feeds by URL
        let parsedBBC = parsed.first { $0.url.absoluteString == "https://bbc.com/feed" }
        let parsedCNN = parsed.first { $0.url.absoluteString == "https://cnn.com/feed" }

        #expect(parsedBBC != nil)
        #expect(parsedBBC?.title == "BBC")
        #expect(parsedBBC?.folderName == "News")

        #expect(parsedCNN != nil)
        #expect(parsedCNN?.title == "CNN")
        #expect(parsedCNN?.folderName == nil)
    }
}
