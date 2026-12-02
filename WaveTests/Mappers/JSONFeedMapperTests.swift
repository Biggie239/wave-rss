import Testing
import Foundation
@testable import Wave

@MainActor
struct JSONFeedMapperTests {
    private let adapter = FeedKitAdapter()
    private let feedURL = URL(string: "https://daringfireball.net/feeds/json")!

    @Test func mapsBasicJSONFeed() throws {
        let json = """
        {
          "version": "https://jsonfeed.org/version/1",
          "title": "Daring Sample",
          "home_page_url": "https://daringfireball.net/",
          "feed_url": "https://daringfireball.net/feeds/json",
          "icon": "https://daringfireball.net/icon.png",
          "items": [
            {
              "id": "https://daringfireball.net/2024/01/post",
              "url": "https://daringfireball.net/2024/01/post",
              "title": "A Post",
              "content_html": "<p>Body <em>text</em>.</p>",
              "summary": "Body summary",
              "date_published": "2024-01-15T10:00:00Z",
              "author": { "name": "John Gruber" }
            }
          ]
        }
        """

        let result = try adapter.parse(data: Data(json.utf8), feedURL: feedURL)

        #expect(result.title == "Daring Sample")
        #expect(result.siteURL == URL(string: "https://daringfireball.net/"))
        #expect(result.iconURL == URL(string: "https://daringfireball.net/icon.png"))

        let item = try #require(result.articles.first)
        #expect(item.title == "A Post")
        #expect(item.url == URL(string: "https://daringfireball.net/2024/01/post"))
        #expect(item.guid == "https://daringfireball.net/2024/01/post")
        #expect(item.summary == "Body summary")
        #expect(item.author == "John Gruber")
        let content = try #require(item.contentEncoded)
        #expect(content.contains("<em>text</em>"))
    }

    @Test func fallsBackToContentTextWhenSummaryMissing() throws {
        let json = """
        {
          "version": "https://jsonfeed.org/version/1",
          "title": "Test",
          "items": [
            {
              "id": "1",
              "url": "https://example.com/1",
              "title": "Plain",
              "content_text": "Plain text body.",
              "date_published": "2024-01-15T10:00:00Z"
            }
          ]
        }
        """

        let result = try adapter.parse(data: Data(json.utf8), feedURL: feedURL)
        let item = try #require(result.articles.first)
        #expect(item.summary == "Plain text body.")
        #expect(item.contentEncoded == nil)
    }

    @Test func prefersBannerImageOverImage() throws {
        let json = """
        {
          "version": "https://jsonfeed.org/version/1",
          "title": "Test",
          "items": [
            {
              "id": "1",
              "url": "https://example.com/1",
              "title": "Visual",
              "image": "https://images.example.com/inline.jpg",
              "banner_image": "https://images.example.com/banner.jpg",
              "date_published": "2024-01-15T10:00:00Z"
            }
          ]
        }
        """

        let result = try adapter.parse(data: Data(json.utf8), feedURL: feedURL)
        let item = try #require(result.articles.first)
        #expect(item.imageURL == URL(string: "https://images.example.com/banner.jpg"))
    }
}
