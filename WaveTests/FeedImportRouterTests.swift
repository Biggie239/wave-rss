import Testing
import Foundation
@testable import Wave

/// Pure tests for the deep-link / "Open with…" routing layer.
struct FeedImportRouterTests {

    // MARK: - feed:// scheme

    @Test func feedSchemeUpgradesToHTTPS() {
        let url = URL(string: "feed://example.com/rss")!
        let pending = FeedImportRouter.route(url: url)
        guard case .remoteURL(let upgraded) = pending?.source else {
            Issue.record("Expected remoteURL")
            return
        }
        #expect(upgraded.absoluteString == "https://example.com/rss")
    }

    @Test func feedSchemePreservesPathAndQuery() {
        let url = URL(string: "feed://example.com/feed.xml?cat=tech")!
        let pending = FeedImportRouter.route(url: url)
        guard case .remoteURL(let upgraded) = pending?.source else {
            Issue.record("Expected remoteURL")
            return
        }
        #expect(upgraded.absoluteString == "https://example.com/feed.xml?cat=tech")
    }

    // MARK: - wave:// scheme

    @Test func waveAddFeedExtractsURLQueryParameter() {
        let raw = "https://example.com/feed"
        let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
        let url = URL(string: "wave://addfeed?url=\(encoded)")!
        let pending = FeedImportRouter.route(url: url)
        guard case .remoteURL(let target) = pending?.source else {
            Issue.record("Expected remoteURL")
            return
        }
        #expect(target.absoluteString == raw)
    }

    @Test func waveAddFeedRejectsMissingURLParameter() {
        let url = URL(string: "wave://addfeed")!
        #expect(FeedImportRouter.route(url: url) == nil)
    }

    @Test func waveAddFeedRejectsNonHTTPTargetScheme() {
        let url = URL(string: "wave://addfeed?url=ftp%3A%2F%2Fexample.com%2Ffeed")!
        #expect(FeedImportRouter.route(url: url) == nil)
    }

    @Test func waveAddFeedRejectsUnknownHost() {
        let url = URL(string: "wave://reset?url=https%3A%2F%2Fexample.com")!
        #expect(FeedImportRouter.route(url: url) == nil)
    }

    // MARK: - http(s) pass-through

    @Test func hTTPSPassThrough() {
        let url = URL(string: "https://example.com/feed.xml")!
        let pending = FeedImportRouter.route(url: url)
        guard case .remoteURL(let target) = pending?.source else {
            Issue.record("Expected remoteURL")
            return
        }
        #expect(target == url)
    }

    @Test func hTTPPassThroughKeptAsIs() {
        // ATS-hardening means the actual fetch may fail later, but the
        // router doesn't second-guess the scheme — the addFeed path
        // owns the HTTPS upgrade. Keeping behaviour predictable here
        // simplifies the test surface.
        let url = URL(string: "http://example.com/feed.xml")!
        let pending = FeedImportRouter.route(url: url)
        guard case .remoteURL(let target) = pending?.source else {
            Issue.record("Expected remoteURL")
            return
        }
        #expect(target == url)
    }

    // MARK: - file:// schemes

    @Test func fileSchemeAcceptsRSSExtension() {
        let url = URL(fileURLWithPath: "/tmp/feed.rss")
        guard case .localFile(let f) = FeedImportRouter.route(url: url)?.source else {
            Issue.record("Expected localFile")
            return
        }
        #expect(f == url)
    }

    @Test func fileSchemeAcceptsXMLExtension() {
        let url = URL(fileURLWithPath: "/tmp/feed.xml")
        guard case .localFile = FeedImportRouter.route(url: url)?.source else {
            Issue.record("Expected localFile")
            return
        }
    }

    @Test func fileSchemeAcceptsAtomExtension() {
        let url = URL(fileURLWithPath: "/tmp/feed.atom")
        guard case .localFile = FeedImportRouter.route(url: url)?.source else {
            Issue.record("Expected localFile")
            return
        }
    }

    @Test func fileSchemeRejectsOtherExtensions() {
        #expect(FeedImportRouter.route(url: URL(fileURLWithPath: "/tmp/foo.html")) == nil)
        #expect(FeedImportRouter.route(url: URL(fileURLWithPath: "/tmp/bar.opml")) == nil)
        #expect(FeedImportRouter.route(url: URL(fileURLWithPath: "/tmp/baz")) == nil)
    }

    // MARK: - Unknown schemes

    @Test func unknownSchemeReturnsNil() {
        #expect(FeedImportRouter.route(url: URL(string: "ftp://example.com/feed")!) == nil)
        #expect(FeedImportRouter.route(url: URL(string: "mailto:foo@example.com")!) == nil)
        #expect(FeedImportRouter.route(url: URL(string: "javascript:alert(1)")!) == nil)
    }
}
