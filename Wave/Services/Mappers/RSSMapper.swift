import Foundation
import FeedKit
import XMLKit

/// Converts FeedKit's `RSSFeed` representation into Wave's `RSSFeedData`.
/// Module-qualified `FeedKit.RSSFeed` is required because Wave already
/// declares its own `RSSFeed` SwiftData model.
nonisolated enum RSSMapper {
    static func map(_ feed: FeedKit.RSSFeed, sourceURL: URL) -> RSSFeedData {
        let channel = feed.channel
        let items = channel?.items ?? []

        // Two-pass image selection: pass 1 collects every item's ordered
        // image-candidate list so the feed-wide boilerplate detector can see
        // all of them at once; pass 2 maps each item, picking its first
        // non-boilerplate candidate. `map` is the one place with visibility
        // over the whole feed, so the recurring-banner detection lives here.
        let candidateLists = items.map { imageCandidates(from: $0, htmlSources: htmlSources(for: $0)) }
        let boilerplate = FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: candidateLists)

        let articles = zip(items, candidateLists).compactMap { item, candidates in
            mapItem(item, candidates: candidates, boilerplate: boilerplate)
        }

        return RSSFeedData(
            title: trimmedNonEmpty(channel?.title) ?? "Untitled Feed",
            description: trimmedNonEmpty(channel?.description),
            siteURL: channel?.link.flatMap(URL.init(string:)),
            iconURL: channel?.image?.url.flatMap(URL.init(string:)),
            articles: articles
        )
    }

    private static func mapItem(
        _ item: RSSFeedItem,
        candidates: [URL],
        boilerplate: Set<String>
    ) -> ArticleData? {
        guard let title = trimmedNonEmpty(item.title),
              let linkString = trimmedNonEmpty(item.link),
              let url = URL(string: linkString) else {
            return nil
        }

        let contentEncoded = trimmedNonEmpty(item.content?.encoded)
        let descriptionRaw = trimmedNonEmpty(item.description)
        // Preserve legacy summary UX: prefer <description> as-is; if absent
        // (common on feeds that ship body only via <content:encoded>), fall
        // back to a stripped version of the encoded content so the article
        // list still has a preview.
        let summary: String?
        if let descriptionRaw {
            summary = HTMLStripper.feedSummary(descriptionRaw)
        } else if let contentEncoded {
            summary = HTMLStripper.feedSummary(contentEncoded)
        } else {
            summary = nil
        }

        let author = trimmedNonEmpty(item.author)
            ?? trimmedNonEmpty(item.dublinCore?.creator)

        let publishedAt = item.pubDate
            ?? item.dublinCore?.date
            ?? Date()

        let guidValue = trimmedNonEmpty(item.guid?.text) ?? linkString

        return ArticleData(
            guid: guidValue,
            title: HTMLStripper.decodeHTMLEntities(title),
            author: author,
            publishedAt: publishedAt,
            url: url,
            summary: summary,
            contentEncoded: contentEncoded,
            imageURL: FeedBoilerplateImageFilter.pick(from: candidates, boilerplate: boilerplate)
        )
    }

    /// HTML bodies an item can carry an `<img>` hero in, content:encoded
    /// first: most WordPress-style feeds embed the hero only inside
    /// `<content:encoded>` and ship a plain-text `<description>`. Shared by
    /// both passes so candidate extraction and summary derivation see the
    /// same sources.
    private static func htmlSources(for item: RSSFeedItem) -> [String] {
        [
            trimmedNonEmpty(item.content?.encoded),
            trimmedNonEmpty(item.description)
        ].compactMap { $0 }
    }

    /// Ordered image-candidate list for one item, same priority as the legacy
    /// single-image parser — `<media:thumbnail>` → `<media:content>` → image
    /// enclosure → `<img>` tags in the HTML body — but returning **all**
    /// deny-passing HTML `<img>` URLs in document order (not just the first)
    /// so the feed-wide boilerplate detector can spot recurring banners.
    private static func imageCandidates(from item: RSSFeedItem, htmlSources: [String]) -> [URL] {
        var candidates: [URL] = []
        var seen = Set<String>()

        func append(_ url: URL) {
            if seen.insert(url.absoluteString).inserted {
                candidates.append(url)
            }
        }

        if let urlString = item.media?.thumbnails?.first?.attributes?.url,
           let url = URL(string: urlString) {
            append(url)
        }

        if let mediaContents = item.media?.contents {
            for content in mediaContents {
                guard let urlString = content.attributes?.url, !urlString.isEmpty else { continue }
                let medium = content.attributes?.medium?.lowercased() ?? ""
                let type = content.attributes?.type?.lowercased() ?? ""
                if medium == "image" || type.hasPrefix("image/") || (medium.isEmpty && type.isEmpty),
                   let url = URL(string: urlString) {
                    append(url)
                }
            }
        }

        if let enclosure = item.enclosure?.attributes,
           let type = enclosure.type, type.hasPrefix("image/"),
           let urlString = enclosure.url, let url = URL(string: urlString) {
            append(url)
        }

        for html in htmlSources {
            for url in HTMLStripper.extractAllImageURLs(from: html) {
                append(url)
            }
        }

        return candidates
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
