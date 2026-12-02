//
//  WaveTests.swift
//  WaveTests
//
//  Created on 22.01.26.
//

import Testing
import Foundation
import UserNotifications
import XCTest
import SwiftData
@testable import Wave

@MainActor
struct WaveTests {



    // MARK: - RSS Parser Tests

    @Test func rSSParserDoesNotCrash() throws {
        // Basic smoke test for the production parse path. Uses a minimal but
        // FeedKit-decodable RSS shape — bare `<channel><title/></channel>`
        // worked under the legacy SAX parser's permissiveness but FeedKit's
        // Codable decoder needs at least one well-formed item structure to
        // succeed. Adding the link element keeps the parse green under both
        // paths (the legacy parser ignores the extra link).
        let rssXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
            <channel>
                <title>Test</title>
                <link>https://example.com</link>
                <description>Smoke test</description>
            </channel>
        </rss>
        """

        let parser = RSSParser()
        let data = rssXML.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/feed.xml")!

        // Should not throw under either flag setting.
        let result = try parser.parse(data: data, feedURL: feedURL)
        #expect(result != nil)
        #expect(result.title == "Test")
    }

    @Test func parseValidRSSFeed() throws {
        // Sample RSS 2.0 feed XML
        let rssXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
            <channel>
                <title>Test Feed</title>
                <link>https://example.com</link>
                <description>A test RSS feed</description>
                <item>
                    <title>Test Article</title>
                    <link>https://example.com/article1</link>
                    <description>Test article description</description>
                    <pubDate>Mon, 23 Jan 2026 12:00:00 GMT</pubDate>
                    <guid>article-1</guid>
                </item>
            </channel>
        </rss>
        """

        let parser = RSSParser()
        let data = rssXML.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        // Test feed metadata
        #expect(result.title == "Test Feed")
        #expect(result.siteURL?.absoluteString == "https://example.com")
        #expect(result.description == "A test RSS feed")

        // Test articles
        #expect(result.articles.count == 1)

        if result.articles.count > 0 {
            #expect(result.articles[0].title == "Test Article")
            #expect(result.articles[0].url.absoluteString == "https://example.com/article1")
            #expect(result.articles[0].guid == "article-1")
            #expect(result.articles[0].summary != nil)
        }
    }

    @Test func parseValidAtomFeed() throws {
        // Sample Atom feed XML
        let atomXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
            <title>Test Atom Feed</title>
            <link href="https://example.com" rel="alternate"/>
            <subtitle>A test Atom feed</subtitle>
            <entry>
                <title>Test Atom Article</title>
                <link href="https://example.com/atom-article1"/>
                <summary>Test atom article description</summary>
                <published>2026-01-23T12:00:00Z</published>
                <id>atom-article-1</id>
            </entry>
        </feed>
        """

        let parser = RSSParser()
        let data = atomXML.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/atom.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "Test Atom Feed")
        #expect(result.articles.count == 1)
        #expect(result.articles[0].title == "Test Atom Article")
    }

    @Test func parseInvalidXML() {
        let invalidXML = "This is not valid XML <>"
        let parser = RSSParser()
        let data = invalidXML.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/feed.xml")!

        #expect(throws: RSSError.self) {
            try parser.parse(data: data, feedURL: feedURL)
        }
    }

    @Test func parseEmptyFeed() throws {
        let emptyRSS = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
            <channel>
                <title>Empty Feed</title>
                <link>https://example.com</link>
                <description>No articles here</description>
            </channel>
        </rss>
        """

        let parser = RSSParser()
        let data = emptyRSS.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "Empty Feed")
        #expect(result.articles.count == 0)
    }

    @Test func parseHTMLEntities() throws {
        let rssWithEntities = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
            <channel>
                <title>Test &amp; Feed</title>
                <link>https://example.com</link>
                <item>
                    <title>Article with &quot;quotes&quot; &amp; ampersands</title>
                    <link>https://example.com/article1</link>
                    <guid>article-1</guid>
                </item>
            </channel>
        </rss>
        """

        let parser = RSSParser()
        let data = rssWithEntities.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.title == "Test & Feed")
        #expect(result.articles[0].title == "Article with \"quotes\" & ampersands")
    }

    // MARK: - OPML Parser Tests

    @Test func parseValidOPML() throws {
        let opmlXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
            <head>
                <title>Test OPML</title>
            </head>
            <body>
                <outline text="Tech News" title="Tech News" type="rss" xmlUrl="https://example.com/tech.xml"/>
                <outline text="Blog Posts" title="Blog Posts" type="rss" xmlUrl="https://example.com/blog.xml"/>
            </body>
        </opml>
        """

        let parser = OPMLParser()
        let data = opmlXML.data(using: .utf8)!

        let result = try parser.parse(data: data)

        #expect(result.count == 2)
        #expect(result[0].title == "Tech News")
        #expect(result[0].url.absoluteString == "https://example.com/tech.xml")
        #expect(result[0].folderName == nil)
        #expect(result[1].title == "Blog Posts")
        #expect(result[1].url.absoluteString == "https://example.com/blog.xml")
    }

    @Test func parseOPMLWithFolders() throws {
        let opmlWithFolders = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
            <body>
                <outline text="Technology">
                    <outline text="Tech Site 1" type="rss" xmlUrl="https://example.com/tech1.xml"/>
                    <outline text="Tech Site 2" type="rss" xmlUrl="https://example.com/tech2.xml"/>
                </outline>
                <outline text="News">
                    <outline text="News Site" type="rss" xmlUrl="https://example.com/news.xml"/>
                </outline>
            </body>
        </opml>
        """

        let parser = OPMLParser()
        let data = opmlWithFolders.data(using: .utf8)!

        let result = try parser.parse(data: data)

        #expect(result.count == 3)
        #expect(result[0].folderName == "Technology")
        #expect(result[1].folderName == "Technology")
        #expect(result[2].folderName == "News")
    }

    @Test func parseEmptyOPML() throws {
        let emptyOPML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
            <body>
            </body>
        </opml>
        """

        let parser = OPMLParser()
        let data = emptyOPML.data(using: .utf8)!

        let result = try parser.parse(data: data)

        #expect(result.count == 0)
    }

    @Test func parseOPMLInvalidXML() {
        let invalidOPML = "Not valid XML"
        let parser = OPMLParser()
        let data = invalidOPML.data(using: .utf8)!

        #expect(throws: RSSError.self) {
            try parser.parse(data: data)
        }
    }

    // MARK: - Search Manager Tests

    @Test func searchManagerFindsResultsAndAppliesFilters() async throws {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let folder = Folder(name: "Tech", colorHex: "007AFF")
        let feed1 = RSSFeed(title: "Tech Feed", url: URL(string: "https://example.com/tech.xml")!, folder: folder)
        let feed2 = RSSFeed(title: "News Feed", url: URL(string: "https://example.com/news.xml")!)

        context.insert(folder)
        context.insert(feed1)
        context.insert(feed2)

        let article1 = Article(
            guid: "1",
            title: "Swift Concurrency",
            author: "Ada",
            publishedAt: Date(),
            url: URL(string: "https://example.com/1")!,
            summary: "Intro to async and await",
            feed: feed1
        )
        article1.fullContent = "Swift concurrency with async await and actors."

        let article2 = Article(
            guid: "2",
            title: "Daily News",
            author: "Bob",
            publishedAt: Date(),
            url: URL(string: "https://example.com/2")!,
            summary: "Breaking stories",
            feed: feed2
        )

        context.insert(article1)
        context.insert(article2)
        try context.save()

        let searchManager = SearchManager(modelContext: context)
        let results = await searchManager.search(query: "concurrency")
        #expect(results.count == 1)
        #expect(results.first?.article.guid == "1")

        let filtered = await searchManager.search(query: "news", filters: SearchFilters(feed: feed2))
        #expect(filtered.count == 1)
        #expect(filtered.first?.article.guid == "2")
    }

    // MARK: - Favicon Fetcher Tests

    @MainActor
    @Test func faviconFetcherAsyncFetch() async {
        // Test async fetch function exists and runs
        let fetcher = FaviconFetcher()
        let feed = RSSFeed(title: "Test", url: URL(string: "https://example.com/feed.xml")!)

        // This will likely return nil in test, but ensures method is accessible
        _ = await fetcher.fetchFavicon(for: feed)
        // No assertion on result since it depends on network, just verify it runs
        #expect(true)
    }

    // MARK: - Model Tests

    @Test func rSSFeedCreation() {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!,
            siteURL: URL(string: "https://example.com")
        )

        #expect(feed.title == "Test Feed")
        #expect(feed.url.absoluteString == "https://example.com/feed.xml")
        #expect(feed.siteURL?.absoluteString == "https://example.com")
        #expect(!feed.autoExtractFullContent)
        #expect(feed.faviconURL == nil)
    }

    @Test func articleCreation() {
        let article = Article(
            guid: "article-1",
            title: "Test Article",
            author: "John Doe",
            publishedAt: Date(),
            url: URL(string: "https://example.com/article1")!,
            summary: "Test summary"
        )

        #expect(article.guid == "article-1")
        #expect(article.title == "Test Article")
        #expect(article.author == "John Doe")
        #expect(article.url.absoluteString == "https://example.com/article1")
        #expect(article.summary == "Test summary")
        #expect(!article.isRead)
        #expect(!article.isStarred)
        #expect(!article.isReadLater)
    }

    @Test func folderCreation() {
        let folder = Folder(name: "Technology", colorHex: "#007AFF")

        #expect(folder.name == "Technology")
        #expect(folder.colorHex == "#007AFF")
    }

    // MARK: - Phase 4: FeedError Classification Tests

    @Test func feedErrorClassifyNoConnection() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        let feedError = FeedError.classify(error)
        guard case .noConnection = feedError else {
            Issue.record("Expected .noConnection, got \(feedError)")
            return
        }
        #expect(feedError.icon == "wifi.slash")
        #expect(feedError.recoverySuggestion != nil)
    }

    @Test func feedErrorClassifyTimeout() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        let feedError = FeedError.classify(error)
        guard case .timeout = feedError else {
            Issue.record("Expected .timeout, got \(feedError)")
            return
        }
        #expect(feedError.icon == "clock.badge.exclamationmark")
    }

    @Test func feedErrorClassifyNotFound() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost)
        let feedError = FeedError.classify(error)
        guard case .notFound = feedError else {
            Issue.record("Expected .notFound, got \(feedError)")
            return
        }
    }

    @Test func feedErrorClassifySSL() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorSecureConnectionFailed)
        let feedError = FeedError.classify(error)
        guard case .sslError = feedError else {
            Issue.record("Expected .sslError, got \(feedError)")
            return
        }
        #expect(feedError.icon == "lock.slash")
    }

    @Test func feedErrorClassifyConnectionLost() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)
        let feedError = FeedError.classify(error)
        guard case .noConnection = feedError else {
            Issue.record("Expected .noConnection, got \(feedError)")
            return
        }
    }

    @Test func feedErrorClassifyUnknown() {
        let error = NSError(domain: "CustomDomain", code: 999)
        let feedError = FeedError.classify(error)
        guard case .unknown = feedError else {
            Issue.record("Expected .unknown, got \(feedError)")
            return
        }
        #expect(feedError.icon == "exclamationmark.triangle")
    }

    // MARK: - Phase 4: ArticleExtractor Tests

    @Test func articleExtractorStripsScripts() {
        let extractor = ArticleExtractor()
        let html = """
        <html><body>
        <script>alert('test');</script>
        <p>Actual content here</p>
        <style>.hidden { display: none; }</style>
        </body></html>
        """
        let result = extractor.extractContent(from: html)
        #expect(!result.contains("alert"))
        #expect(!result.contains("display: none"))
        #expect(result.contains("Actual content"))
    }

    @Test func articleExtractorFindsArticleTag() {
        let extractor = ArticleExtractor()
        let html = """
        <html><body>
        <nav>Navigation stuff</nav>
        <article>
        <p>This is the main article content</p>
        </article>
        <footer>Footer stuff</footer>
        </body></html>
        """
        let result = extractor.extractContent(from: html)
        #expect(result.contains("main article content"))
    }

    // MARK: - Phase 4: OPML Exporter Tests

    @MainActor
    @Test func oPMLExporterGeneratesValidXML() {
        let exporter = OPMLExporter()
        let feed1 = RSSFeed(title: "Test Feed", url: URL(string: "https://example.com/feed.xml")!)
        let feed2 = RSSFeed(title: "Another Feed", url: URL(string: "https://example.com/feed2.xml")!, siteURL: URL(string: "https://example.com"))

        let result = exporter.generateOPML(feeds: [feed1, feed2], folders: [])

        #expect(result.hasPrefix("<?xml version=\"1.0\""))
        #expect(result.contains("<opml version=\"2.0\">"))
        #expect(result.contains("Test Feed"))
        #expect(result.contains("https://example.com/feed.xml"))
        #expect(result.contains("htmlUrl=\"https://example.com\""))
        #expect(result.contains("</opml>"))
    }

    @MainActor
    @Test func oPMLExporterEscapesSpecialCharacters() {
        let exporter = OPMLExporter()
        let feed = RSSFeed(title: "Feed & <News>", url: URL(string: "https://example.com/feed.xml")!)

        let result = exporter.generateOPML(feeds: [feed], folders: [])

        #expect(result.contains("Feed &amp; &lt;News&gt;"))
        #expect(!result.contains("Feed & <News>"))
    }

    // MARK: - Phase 4: User Model Tests

    @Test func userCreationWithProfile() {
        let user = User(email: "test@example.com", displayName: "Test User")

        #expect(user.email == "test@example.com")
        #expect(user.displayName == "Test User")
        #expect(user.profileImageData == nil)
        #expect(!user.hasCompletedOnboarding)
        #expect(user.preferredTheme == "system")
        #expect(user.fontSize == 17.0)
    }

    @Test func userProfileImageData() {
        let user = User(email: "test@example.com")
        #expect(user.profileImageData == nil)

        let imageData = "fake image data".data(using: .utf8)
        user.profileImageData = imageData
        #expect(user.profileImageData != nil)
        #expect(user.profileImageData == imageData)
    }

    // MARK: - Phase 4: RSS Parser Multi-Article Test

    @Test func parseMultipleArticles() throws {
        let rssXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
            <channel>
                <title>Multi Article Feed</title>
                <item>
                    <title>First</title>
                    <link>https://example.com/1</link>
                    <guid>guid-1</guid>
                </item>
                <item>
                    <title>Second</title>
                    <link>https://example.com/2</link>
                    <guid>guid-2</guid>
                </item>
                <item>
                    <title>Third</title>
                    <link>https://example.com/3</link>
                    <guid>guid-3</guid>
                </item>
            </channel>
        </rss>
        """

        let parser = RSSParser()
        let data = rssXML.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/feed.xml")!

        let result = try parser.parse(data: data, feedURL: feedURL)

        #expect(result.articles.count == 3)
        #expect(result.articles[0].title == "First")
        #expect(result.articles[1].title == "Second")
        #expect(result.articles[2].title == "Third")
    }

    // MARK: - Phase 4: Nested Folder OPML Test

    @Test func parseNestedFolderOPML() throws {
        let opml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
            <body>
                <outline text="Tech">
                    <outline text="Apple">
                        <outline text="MacRumors" type="rss" xmlUrl="https://macrumors.com/rss"/>
                    </outline>
                    <outline text="TechCrunch" type="rss" xmlUrl="https://techcrunch.com/rss"/>
                </outline>
                <outline text="News">
                    <outline text="BBC" type="rss" xmlUrl="https://bbc.com/rss"/>
                </outline>
            </body>
        </opml>
        """

        let parser = OPMLParser()
        let data = opml.data(using: .utf8)!
        let result = try parser.parse(data: data)

        #expect(result.count == 3)
        // MacRumors should be in "Apple" subfolder
        #expect(result[0].folderName == "Apple")
        // TechCrunch should be in "Tech" folder
        #expect(result[1].folderName == "Tech")
        // BBC should be in "News" folder
        #expect(result[2].folderName == "News")
    }

    // MARK: - Phase 4: RSSFeed Sort Order Test

    @Test func rSSFeedSortOrder() {
        let feed1 = RSSFeed(title: "A Feed", url: URL(string: "https://a.com")!)
        let feed2 = RSSFeed(title: "B Feed", url: URL(string: "https://b.com")!)

        feed1.sortOrder = 2
        feed2.sortOrder = 1

        let sorted = [feed1, feed2].sorted(by: { $0.sortOrder < $1.sortOrder })
        #expect(sorted[0].title == "B Feed")
        #expect(sorted[1].title == "A Feed")
    }

    // MARK: - Background Refresh Result Classification

    @Test func backgroundRefreshResultClassificationSuccess() {
        let result = BackgroundRefreshManager.classifyRunResult(totalFeeds: 3, succeeded: 3, failed: 0)
        #expect(result == .success(refreshedFeeds: 3))
    }

    @Test func backgroundRefreshResultClassificationPartialSuccess() {
        let result = BackgroundRefreshManager.classifyRunResult(totalFeeds: 3, succeeded: 2, failed: 1)
        #expect(result == .partialSuccess(refreshedFeeds: 2, failedFeeds: 1))
    }

    @Test func backgroundRefreshResultClassificationFailed() {
        let result = BackgroundRefreshManager.classifyRunResult(totalFeeds: 2, succeeded: 0, failed: 2)
        #expect(result == .failed)
    }

    @Test func backgroundRefreshResultClassificationNoFeeds() {
        let result = BackgroundRefreshManager.classifyRunResult(totalFeeds: 0, succeeded: 0, failed: 0)
        #expect(result == .skippedNoFeeds)
    }

    // MARK: - Home Read Filter

    @Test func homeReadFilterIncludesRules() {
        #expect(HomeReadFilter.includes(isRead: false, for: .unread))
        #expect(!HomeReadFilter.includes(isRead: true, for: .unread))
        #expect(HomeReadFilter.includes(isRead: false, for: .all))
        #expect(HomeReadFilter.includes(isRead: true, for: .all))
    }
}

@MainActor
final class WaveParsingPerformanceTests: XCTestCase {
    func testRSSParsingPerformance() throws {
        var items = ""
        for i in 1...100 {
            items += """
            <item>
                <title>Article \(i)</title>
                <link>https://example.com/article\(i)</link>
                <description>Description for article \(i)</description>
                <pubDate>Mon, 23 Jan 2026 12:00:00 GMT</pubDate>
                <guid>article-\(i)</guid>
            </item>
            """
        }

        let largeRSS = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
            <channel>
                <title>Large Feed</title>
                <link>https://example.com</link>
                \(items)
            </channel>
        </rss>
        """

        let parser = RSSParser()
        let data = largeRSS.data(using: .utf8)!
        let feedURL = URL(string: "https://example.com/feed.xml")!

        measure {
            _ = try? parser.parse(data: data, feedURL: feedURL)
        }
    }

    func testOPMLParsingPerformance() throws {
        var outlines = ""
        for i in 1...100 {
            outlines += """
            <outline text="Feed \(i)" title="Feed \(i)" type="rss" xmlUrl="https://example.com/feed\(i).xml"/>
            """
        }

        let largeOPML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
            <body>
                \(outlines)
            </body>
        </opml>
        """

        let parser = OPMLParser()
        let data = largeOPML.data(using: .utf8)!

        measure {
            _ = try? parser.parse(data: data)
        }
    }
}

extension ProcessGlobalUserDefaultsTests {
@MainActor
final class BadgePreferenceTests {
    init() {
        resetBadgeDefaults()
    }

    nonisolated deinit {
        resetBadgeDefaults()
    }

    nonisolated private func resetBadgeDefaults() {
        UserDefaults.standard.removeObject(forKey: Constants.UserDefaultsKeys.showUnreadBadge)
    }

    @Test func badgeManagerUpdateWithFeeds() {
        UserDefaults.standard.set(true, forKey: Constants.UserDefaultsKeys.showUnreadBadge)
        BadgeManager.shared.updateAppBadge(totalUnread: 8)
    }

    @Test func badgeManagerWhenDisabled() {
        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.showUnreadBadge)
        BadgeManager.shared.updateAppBadge(totalUnread: 10)

        let badgeEnabled = UserDefaults.standard.object(forKey: Constants.UserDefaultsKeys.showUnreadBadge) as? Bool
        #expect(badgeEnabled == false)
    }

    @Test func badgeManagerPreferenceCheck() {
        UserDefaults.standard.set(true, forKey: Constants.UserDefaultsKeys.showUnreadBadge)
        let enabled = UserDefaults.standard.object(forKey: Constants.UserDefaultsKeys.showUnreadBadge) as? Bool ?? true
        #expect(enabled)

        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.showUnreadBadge)
        let disabled = UserDefaults.standard.object(forKey: Constants.UserDefaultsKeys.showUnreadBadge) as? Bool ?? true
        #expect(!disabled)
    }
}
}

struct AppBadgeAuthorizationPlanTests {
    @Test func clearsWithoutPromptWhenPreferenceIsOff() {
        let plan = AppBadgeAuthorizationPlan.reconcile(
            wantsBadge: false,
            authorization: .notDetermined,
            badgeSetting: .disabled
        )
        #expect(plan == .apply)
    }

    @Test func writesWhenSystemBadgeIsEnabled() {
        let plan = AppBadgeAuthorizationPlan.reconcile(
            wantsBadge: true,
            authorization: .authorized,
            badgeSetting: .enabled
        )
        #expect(plan == .apply)
    }

    @Test func settingsToggleMayPromptWhileUndecided() {
        let plan = AppBadgeAuthorizationPlan.userEnable(
            authorization: .notDetermined,
            badgeSetting: .notSupported
        )
        #expect(plan == .requestThenApply)
    }

    @Test func launchAndRefreshNeverPrompt() {
        let freshLaunch = AppBadgeAuthorizationPlan.reconcile(
            wantsBadge: true,
            authorization: .notDetermined,
            badgeSetting: .notSupported
        )
        let background = AppBadgeAuthorizationPlan.reconcile(
            wantsBadge: true,
            authorization: .notDetermined,
            badgeSetting: .disabled
        )
        #expect(freshLaunch == .skip)
        #expect(background == .skip)
    }

    @Test func deniedToggleDoesNotPromptOrImplyAPreferenceWrite() {
        let denied = AppBadgeAuthorizationPlan.userEnable(
            authorization: .denied,
            badgeSetting: .disabled
        )
        #expect(denied == .skip)
    }
}

struct BadgeEnableResolutionTests {
    @Test func currentGrantAppliesAndDenialSnapsOff() {
        #expect(BadgeEnableResolution.resolve(
            isCancelled: false,
            requestedGeneration: 1,
            currentGeneration: 1,
            granted: true
        ) == .apply)
        #expect(BadgeEnableResolution.resolve(
            isCancelled: false,
            requestedGeneration: 1,
            currentGeneration: 1,
            granted: false
        ) == .snapOff)
    }

    @Test func disableThenGrantLeavesTheBadgeOff() {
        var preferenceOn = true
        var badgeCount = 4
        var generation = 1
        let requestedGeneration = generation

        generation += 1
        preferenceOn = false
        badgeCount = 0

        let resolution = BadgeEnableResolution.resolve(
            isCancelled: true,
            requestedGeneration: requestedGeneration,
            currentGeneration: generation,
            granted: true
        )
        if resolution == .apply {
            preferenceOn = true
            badgeCount = 8
        }
        #expect(resolution == .ignore)
        #expect(preferenceOn == false)
        #expect(badgeCount == 0)
    }

    @Test func cancelledGrantDoesNotApplyEvenOnTheSameGeneration() {
        #expect(BadgeEnableResolution.resolve(
            isCancelled: true,
            requestedGeneration: 2,
            currentGeneration: 2,
            granted: true
        ) == .ignore)
    }
}
