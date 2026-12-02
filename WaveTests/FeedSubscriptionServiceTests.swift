import Testing
import Foundation
import SwiftData
@testable import Wave

/// Unit tests for `FeedSubscriptionService` — Phase 2 extraction
/// from `FeedManager`. Covers the pure helpers (URL upgrade,
/// HTML detection, autodiscovery) and the HTTPS-migration path
/// against an in-memory ModelContext.
///
/// The networking part of `subscribe(to:folder:)` is intentionally
/// not exercised here — that needs a `URLProtocol`-mocked session,
/// which would be useful infrastructure to share across multiple
/// services and is tracked as a separate ticket. The pure-helper
/// surface gets the most coverage here because that's the part most
/// likely to regress when the autodiscovery patterns evolve.
@MainActor
struct FeedSubscriptionServiceTests {

    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    // MARK: - upgradedToHTTPS

    @Test func upgradesPlainHTTP() {
        let url = URL(string: "http://example.com/feed.xml")!
        let upgraded = FeedSubscriptionService.upgradedToHTTPS(url)
        #expect(upgraded?.absoluteString == "https://example.com/feed.xml")
    }

    @Test func hTTPSPassesThroughAsNil() {
        // The contract is "returns nil when no upgrade was needed".
        // Callers use `?? url` to default to the original.
        let url = URL(string: "https://example.com/feed.xml")!
        #expect(FeedSubscriptionService.upgradedToHTTPS(url) == nil)
    }

    @Test func customSchemeReturnsNil() {
        let url = URL(string: "feed://example.com/rss")!
        #expect(FeedSubscriptionService.upgradedToHTTPS(url) == nil)
    }

    @Test func upgradePreservesQueryAndFragment() {
        let url = URL(string: "http://example.com/feed?cat=tech#latest")!
        let upgraded = FeedSubscriptionService.upgradedToHTTPS(url)
        #expect(upgraded?.absoluteString == "https://example.com/feed?cat=tech#latest")
    }

    // MARK: - isHTMLResponse

    @Test func isHTMLDetectsContentTypeHeader() {
        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "text/html; charset=utf-8"]
        )!
        #expect(FeedSubscriptionService.isHTMLResponse(data: Data(), response: response))
    }

    @Test func isHTMLDetectsDoctypeBody() {
        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "application/octet-stream"]
        )!
        let data = "<!DOCTYPE html><html><head><title>x</title></head><body></body></html>".data(using: .utf8)!
        #expect(FeedSubscriptionService.isHTMLResponse(data: data, response: response))
    }

    @Test func isHTMLDetectsBareHTMLTag() {
        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil,
            headerFields: nil
        )!
        let data = "<html><head></head><body></body></html>".data(using: .utf8)!
        #expect(FeedSubscriptionService.isHTMLResponse(data: data, response: response))
    }

    @Test func isNotHTMLForFeedXML() {
        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "application/rss+xml"]
        )!
        let data = """
        <?xml version="1.0"?><rss version="2.0"><channel><title>x</title></channel></rss>
        """.data(using: .utf8)!
        #expect(FeedSubscriptionService.isHTMLResponse(data: data, response: response) == false)
    }

    @Test func isNotHTMLForAtomXML() {
        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Type": "application/atom+xml"]
        )!
        let data = """
        <?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"><title>x</title></feed>
        """.data(using: .utf8)!
        #expect(FeedSubscriptionService.isHTMLResponse(data: data, response: response) == false)
    }

    // MARK: - discoverRSSFeed

    @Test func discoversRSSLinkTagDoubleQuoted() {
        let html = """
        <html><head>
        <link rel="alternate" type="application/rss+xml" href="https://example.com/rss.xml" title="Example">
        </head><body></body></html>
        """
        let result = FeedSubscriptionService.discoverRSSFeed(
            in: html.data(using: .utf8)!,
            baseURL: URL(string: "https://example.com")!
        )
        #expect(result?.absoluteString == "https://example.com/rss.xml")
    }

    @Test func discoversAtomLinkTagSingleQuoted() {
        let html = """
        <html><head>
        <link rel='alternate' type='application/atom+xml' href='https://example.com/atom.xml'>
        </head></html>
        """
        let result = FeedSubscriptionService.discoverRSSFeed(
            in: html.data(using: .utf8)!,
            baseURL: URL(string: "https://example.com")!
        )
        #expect(result?.absoluteString == "https://example.com/atom.xml")
    }

    @Test func discoversWithReverseAttributeOrder() {
        // href= comes before type= — the second pattern in the regex list.
        let html = """
        <html><head>
        <link rel="alternate" href="https://example.com/feed" type="application/rss+xml">
        </head></html>
        """
        let result = FeedSubscriptionService.discoverRSSFeed(
            in: html.data(using: .utf8)!,
            baseURL: URL(string: "https://example.com")!
        )
        #expect(result?.absoluteString == "https://example.com/feed")
    }

    @Test func discoversResolvesRelativeHref() {
        let html = """
        <html><head>
        <link rel="alternate" type="application/rss+xml" href="/blog/feed.xml">
        </head></html>
        """
        let result = FeedSubscriptionService.discoverRSSFeed(
            in: html.data(using: .utf8)!,
            baseURL: URL(string: "https://example.com/path/")!
        )
        #expect(result?.absoluteString == "https://example.com/blog/feed.xml")
    }

    @Test func discoversFallsBackToCommonPath() {
        // No <link> tag. The fallback returns the first conventional
        // path (`/feed`) — the caller then re-fetches it; if that
        // doesn't resolve to a feed, the parser will throw.
        let html = "<html><body>Just a homepage</body></html>"
        let result = FeedSubscriptionService.discoverRSSFeed(
            in: html.data(using: .utf8)!,
            baseURL: URL(string: "https://example.com")!
        )
        #expect(result != nil)
        #expect(result?.host == "example.com")
        #expect(result?.path == "/feed")
    }

    @Test func discoversReturnsNilForNonUTF8Garbage() {
        // Random bytes that aren't valid UTF-8 — should return nil
        // instead of crashing or false-positiving on the fallback.
        var bytes: [UInt8] = [0xFF, 0xFE, 0xFD, 0xFC, 0xFB]
        bytes.append(contentsOf: Array(repeating: 0xFA, count: 100))
        let data = Data(bytes)
        let result = FeedSubscriptionService.discoverRSSFeed(
            in: data,
            baseURL: URL(string: "https://example.com")!
        )
        #expect(result == nil)
    }

    // MARK: - migrateLegacyHTTPFeedsToHTTPS

    @Test func migrationUpgradesHTTPFeeds() throws {
        let context = try makeModelContext()
        let service = FeedSubscriptionService(modelContext: context)

        let f1 = RSSFeed(title: "A", url: URL(string: "http://example.com/feed1")!)
        let f2 = RSSFeed(title: "B", url: URL(string: "https://example.com/feed2")!)
        context.insert(f1); context.insert(f2)
        try context.save()

        let migratedCount = service.migrateLegacyHTTPFeedsToHTTPS()

        #expect(migratedCount == 1)
        #expect(f1.url.absoluteString == "https://example.com/feed1")
        #expect(f2.url.absoluteString == "https://example.com/feed2")
    }

    @Test func migrationUpgradesSiteURLToo() throws {
        let context = try makeModelContext()
        let service = FeedSubscriptionService(modelContext: context)

        let feed = RSSFeed(title: "A", url: URL(string: "https://example.com/feed")!)
        feed.siteURL = URL(string: "http://example.com/blog")
        context.insert(feed)
        try context.save()

        // Feed URL is already HTTPS, but siteURL is HTTP. The siteURL
        // upgrade does NOT bump the migrated count (which only reflects
        // feed-URL changes), but it still mutates the model.
        _ = service.migrateLegacyHTTPFeedsToHTTPS()

        #expect(feed.siteURL?.absoluteString == "https://example.com/blog")
    }

    @Test func migrationIsIdempotent() throws {
        let context = try makeModelContext()
        let service = FeedSubscriptionService(modelContext: context)

        let feed = RSSFeed(title: "A", url: URL(string: "http://example.com/feed")!)
        context.insert(feed)
        try context.save()

        let firstRun = service.migrateLegacyHTTPFeedsToHTTPS()
        let secondRun = service.migrateLegacyHTTPFeedsToHTTPS()
        let thirdRun = service.migrateLegacyHTTPFeedsToHTTPS()

        #expect(firstRun == 1)
        #expect(secondRun == 0)
        #expect(thirdRun == 0)
        #expect(feed.url.absoluteString == "https://example.com/feed")
    }

    @Test func migrationOnEmptyStoreIsZero() throws {
        let context = try makeModelContext()
        let service = FeedSubscriptionService(modelContext: context)

        #expect(service.migrateLegacyHTTPFeedsToHTTPS() == 0)
    }
}
