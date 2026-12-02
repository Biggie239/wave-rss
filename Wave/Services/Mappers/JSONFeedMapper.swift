import Foundation
import FeedKit

/// Converts FeedKit's `JSONFeed` representation into Wave's `RSSFeedData`.
/// Targets jsonfeed.org/version/1 and 1.1; FeedKit 10.4 exposes a single
/// `author` field rather than v1.1's `authors[]`, so we use that directly.
nonisolated enum JSONFeedMapper {
    static func map(_ feed: FeedKit.JSONFeed, sourceURL: URL) -> RSSFeedData {
        let articles = (feed.items ?? []).compactMap { mapItem($0, feedAuthor: feed.author) }
        // JSON Feed prefers `icon` (large) over `favicon` (small) for source-list
        // display, but Wave's icon pipeline expects a single value — pick icon
        // when present, otherwise favicon.
        let iconURL = trimmedNonEmpty(feed.icon).flatMap(URL.init(string:))
            ?? trimmedNonEmpty(feed.favicon).flatMap(URL.init(string:))

        return RSSFeedData(
            title: trimmedNonEmpty(feed.title) ?? "Untitled Feed",
            description: trimmedNonEmpty(feed.description),
            siteURL: trimmedNonEmpty(feed.homePageURL).flatMap(URL.init(string:)),
            iconURL: iconURL,
            articles: articles
        )
    }

    private static func mapItem(_ item: JSONFeedItem, feedAuthor: JSONFeedAuthor?) -> ArticleData? {
        guard let title = trimmedNonEmpty(item.title) ?? trimmedNonEmpty(item.summary),
              let urlString = trimmedNonEmpty(item.url) ?? trimmedNonEmpty(item.externalURL),
              let url = URL(string: urlString) else {
            return nil
        }

        let contentEncoded = trimmedNonEmpty(item.contentHtml)
        let summaryRaw = trimmedNonEmpty(item.summary)

        let summary: String?
        if let summaryRaw {
            summary = HTMLStripper.stripHTML(summaryRaw)
        } else if let plain = trimmedNonEmpty(item.contentText) {
            summary = plain
        } else if let contentEncoded {
            summary = HTMLStripper.stripHTML(contentEncoded)
        } else {
            summary = nil
        }

        let author = trimmedNonEmpty(item.author?.name)
            ?? trimmedNonEmpty(feedAuthor?.name)

        let publishedAt = item.datePublished
            ?? item.dateModified
            ?? Date()

        let guid = trimmedNonEmpty(item.id) ?? urlString

        let imageURL: URL? = {
            if let bannerString = trimmedNonEmpty(item.bannerImage),
               let url = URL(string: bannerString) {
                return url
            }
            if let imageString = trimmedNonEmpty(item.image),
               let url = URL(string: imageString) {
                return url
            }
            if let html = contentEncoded,
               let url = HTMLStripper.extractImageURL(from: html) {
                return url
            }
            return nil
        }()

        return ArticleData(
            guid: guid,
            title: HTMLStripper.decodeHTMLEntities(title),
            author: author,
            publishedAt: publishedAt,
            url: url,
            summary: summary,
            contentEncoded: contentEncoded,
            imageURL: imageURL
        )
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
