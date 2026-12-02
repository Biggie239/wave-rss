import Foundation
import FeedKit
import XMLKit

/// Converts FeedKit's `AtomFeed` representation into Wave's `RSSFeedData`.
nonisolated enum AtomMapper {
    static func map(_ feed: FeedKit.AtomFeed, sourceURL: URL) -> RSSFeedData {
        let entries = (feed.entries ?? []).compactMap { mapEntry($0) }

        // Atom <icon> wins; <logo> is the fallback per RFC 4287 §4.2.4–4.2.8.
        let iconURL = trimmedNonEmpty(feed.icon).flatMap(URL.init(string:))
            ?? trimmedNonEmpty(feed.logo).flatMap(URL.init(string:))

        return RSSFeedData(
            title: trimmedNonEmpty(feed.title?.text) ?? "Untitled Feed",
            description: trimmedNonEmpty(feed.subtitle?.text),
            siteURL: alternateLinkURL(in: feed.links),
            iconURL: iconURL,
            articles: entries
        )
    }

    private static func mapEntry(_ entry: AtomFeedEntry) -> ArticleData? {
        guard let title = trimmedNonEmpty(entry.title),
              let url = alternateLinkURL(in: entry.links) else {
            return nil
        }

        // Atom <content> may carry HTML, XHTML, or plain text. Treat html /
        // xhtml as the full body; preserve plain text in summary only.
        let contentEncoded: String?
        if let contentValue = trimmedNonEmpty(entry.content?.text) {
            let type = entry.content?.attributes?.type?.lowercased() ?? "text"
            contentEncoded = (type == "html" || type == "xhtml") ? contentValue : nil
        } else {
            contentEncoded = nil
        }

        let summaryRaw = trimmedNonEmpty(entry.summary?.text)
        let summary: String?
        if let summaryRaw {
            summary = HTMLStripper.stripHTML(summaryRaw)
        } else if let contentEncoded {
            summary = HTMLStripper.stripHTML(contentEncoded)
        } else if let plainContent = trimmedNonEmpty(entry.content?.text) {
            summary = HTMLStripper.stripHTML(plainContent)
        } else {
            summary = nil
        }

        let author = composedAuthor(from: entry.authors)
            ?? trimmedNonEmpty(entry.dublinCore?.creator)

        let publishedAt = entry.published
            ?? entry.updated
            ?? entry.dublinCore?.date
            ?? Date()

        let guid = trimmedNonEmpty(entry.id) ?? url.absoluteString

        return ArticleData(
            guid: guid,
            title: HTMLStripper.decodeHTMLEntities(title),
            author: author,
            publishedAt: publishedAt,
            url: url,
            summary: summary,
            contentEncoded: contentEncoded,
            imageURL: extractImageURL(from: entry)
        )
    }

    /// Picks the alternate (or first non-empty href) link, matching how
    /// the legacy parser used the last seen `<link href>` value.
    private static func alternateLinkURL(in links: [AtomFeedLink]?) -> URL? {
        guard let links, !links.isEmpty else { return nil }

        if let alternate = links.first(where: { $0.attributes?.rel == "alternate" }),
           let href = alternate.attributes?.href, let url = URL(string: href) {
            return url
        }

        if let first = links.first(where: { ($0.attributes?.rel ?? "alternate") == "alternate" }),
           let href = first.attributes?.href, let url = URL(string: href) {
            return url
        }

        // Fall back to any link with an href, preferring those without rel="self"/etc.
        for link in links {
            guard let href = link.attributes?.href, !href.isEmpty,
                  let url = URL(string: href) else { continue }
            let rel = link.attributes?.rel ?? ""
            if rel != "self" && rel != "hub" && rel != "next" {
                return url
            }
        }

        return nil
    }

    private static func composedAuthor(from authors: [AtomFeedAuthor]?) -> String? {
        guard let authors, !authors.isEmpty else { return nil }
        let names = authors.compactMap { trimmedNonEmpty($0.name) }
        if !names.isEmpty {
            return names.joined(separator: ", ")
        }
        // Fallback: emails when no <name> was given.
        let emails = authors.compactMap { trimmedNonEmpty($0.email) }
        return emails.isEmpty ? nil : emails.joined(separator: ", ")
    }

    private static func extractImageURL(from entry: AtomFeedEntry) -> URL? {
        if let urlString = entry.media?.thumbnails?.first?.attributes?.url,
           let url = URL(string: urlString) {
            return url
        }

        if let mediaContents = entry.media?.contents {
            for content in mediaContents {
                guard let urlString = content.attributes?.url, !urlString.isEmpty else { continue }
                let medium = content.attributes?.medium?.lowercased() ?? ""
                let type = content.attributes?.type?.lowercased() ?? ""
                if medium == "image" || type.hasPrefix("image/") || (medium.isEmpty && type.isEmpty),
                   let url = URL(string: urlString) {
                    return url
                }
            }
        }

        // Atom enclosures live as <link rel="enclosure">.
        if let links = entry.links {
            for link in links where link.attributes?.rel == "enclosure" {
                guard let type = link.attributes?.type, type.hasPrefix("image/"),
                      let href = link.attributes?.href,
                      let url = URL(string: href) else { continue }
                return url
            }
        }

        if let html = trimmedNonEmpty(entry.content?.text),
           let url = HTMLStripper.extractImageURL(from: html) {
            return url
        }

        return nil
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
