import CoreTransferable
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Wave

/// Sharing an article with other apps through Siri or Shortcuts (B-107).
@MainActor
struct ArticleSharingTests {
    private func entity(link: URL?) -> ArticleEntity {
        ArticleEntity(ArticleSnapshot(
            id: UUID(),
            title: "Swift 7 is here",
            feedName: "Swift Blog",
            isRead: false,
            isReadLater: false,
            link: link
        ))
    }

    @Test(arguments: [
        "https://example.com/post",
        "http://example.com/post",
        "HTTPS://Example.com/post",
    ])
    func webLinksAreShareable(_ text: String) throws {
        let url = try #require(URL(string: text))
        #expect(ArticleSnapshot.shareableLink(url) == url)
    }

    @Test(arguments: [
        "about:blank",
        "file:///private/var/article.html",
        "mailto:someone@example.com",
        "javascript:alert(1)",
        "https:///no-host",
        "https://user:secret@example.com/post",
        "https://user@example.com/post",
    ])
    func otherLinksStayInTheApp(_ text: String) throws {
        let url = try #require(URL(string: text))
        #expect(ArticleSnapshot.shareableLink(url) == nil)
    }

    @Test func missingLinkStaysMissing() {
        #expect(ArticleSnapshot.shareableLink(nil) == nil)
    }

    @Test func entityCarriesTheLink() throws {
        let url = try #require(URL(string: "https://example.com/post"))
        #expect(entity(link: url).link == url)
    }

    /// Whoever builds the snapshot, the entity only keeps a shareable link.
    @Test(arguments: ["https://user:secret@example.com/post", "file:///private/var/a.html", "about:blank"])
    func entityDropsAnUncheckedLink(_ text: String) async throws {
        let article = entity(link: try #require(URL(string: text)))

        #expect(article.link == nil)
        let data = try await article.exported(as: .plainText)
        #expect(String(decoding: data, as: UTF8.self) == "Swift 7 is here")
        await #expect(throws: (any Error).self) {
            _ = try await article.exported(as: .url)
        }
    }

    /// A link set after creation is checked again on the way out.
    @Test func aLaterUncheckedLinkDoesNotLeave() async throws {
        var article = entity(link: nil)
        article.link = try #require(URL(string: "https://user:secret@example.com/post"))

        let data = try await article.exported(as: .plainText)
        #expect(String(decoding: data, as: UTF8.self) == "Swift 7 is here")
        await #expect(throws: (any Error).self) {
            _ = try await article.exported(as: .url)
        }
    }

    @Test func textHoldsTitleAndLink() async throws {
        let url = try #require(URL(string: "https://example.com/post"))
        let data = try await entity(link: url).exported(as: .plainText)
        #expect(String(decoding: data, as: UTF8.self) == "Swift 7 is here\nhttps://example.com/post")
    }

    /// Shortcuts passes on the first type. With the link first, Notes got an
    /// unreadable attachment instead of title and link.
    @Test func textIsOfferedBeforeTheLink() throws {
        let url = try #require(URL(string: "https://example.com/post"))
        let types = entity(link: url).exportedContentTypes()
        #expect(try #require(types.first).conforms(to: .plainText))
        #expect(types.contains(.url))
    }

    @Test func linkIsExportedAsURL() async throws {
        let url = try #require(URL(string: "https://example.com/post"))
        let data = try await entity(link: url).exported(as: .url)
        #expect(try await URL(importing: data, contentType: .url) == url)
    }

    @Test func withoutLinkOnlyTheTitleIsShared() async throws {
        let article = entity(link: nil)
        let data = try await article.exported(as: .plainText)
        #expect(String(decoding: data, as: UTF8.self) == "Swift 7 is here")
        await #expect(throws: (any Error).self) {
            _ = try await article.exported(as: .url)
        }
    }

    // MARK: - Title and link action

    @Test func actionReturnsTitleAndLinkAsText() throws {
        let url = try #require(URL(string: "https://example.com/post"))
        #expect(ArticleTitleAndLinkIntent.text(for: [entity(link: url)])
            == "Swift 7 is here\nhttps://example.com/post")
    }

    @Test func actionSeparatesArticlesWithABlankLine() throws {
        let url = try #require(URL(string: "https://example.com/post"))
        #expect(ArticleTitleAndLinkIntent.text(for: [entity(link: url), entity(link: nil)])
            == "Swift 7 is here\nhttps://example.com/post\n\nSwift 7 is here")
    }

    @Test func actionWithoutArticlesReturnsEmptyText() {
        #expect(ArticleTitleAndLinkIntent.text(for: []).isEmpty)
    }

    /// Also a link set after creation is checked before the action returns it.
    @Test func actionKeepsAnUncheckedLinkInTheApp() throws {
        var article = entity(link: nil)
        article.link = try #require(URL(string: "https://user:secret@example.com/post"))
        #expect(ArticleTitleAndLinkIntent.text(for: [article]) == "Swift 7 is here")
    }
}
