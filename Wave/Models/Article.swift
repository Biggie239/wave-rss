import SwiftUI
import SwiftData

@Model
final class Article {
    var id: UUID = UUID()
    var guid: String = ""
    var title: String = ""
    var author: String?
    var publishedAt: Date = Date()
    var url: URL = URL(string: "about:blank") ?? URL(fileURLWithPath: "/")
    var summary: String?
    /// Full HTML body shipped by the feed (`<content:encoded>`, Atom
    /// `<content type="html">`, or JSON Feed `content_html`). Populated at
    /// parse time when available so Phase 1's FeedFulltextAnalyzer can
    /// skip web fetching for full-text feeds.
    var contentEncoded: String?
    var fullContent: String?
    /// PaywallStatus.storageKind ("free" / "soft" / "hard"). Nil for
    /// articles ingested before Phase 4b2 — treated as "free" by the
    /// reader. Stored as a primitive String so SwiftData lightweight
    /// migration handles existing user databases without a migration plan.
    var paywallStatusKind: String?
    /// PaywallReason.rawValue (e.g. "domainAllowlistMetered"). Nil when
    /// kind is "free" / nil or when the reason wasn't preserved.
    var paywallReasonRaw: String?
    var imageURL: URL?
    var isRead: Bool = false
    var isStarred: Bool = false
    var isReadLater: Bool = false
    var isDownloaded: Bool = false
    var downloadedAt: Date?
    var cachedImagePath: String?
    var createdAt: Date = Date()
    var extractionError: ExtractionError? = nil
    var extractionRecoveryInfo: String? = nil

    /// AI-generated TL;DR summary (1-2 sentences)
    var aiSummaryShort: String?
    /// AI-generated key takeaways (JSON-encoded [String])
    var aiKeyTakeaways: Data?
    /// When the AI summary was generated
    var aiSummaryGeneratedAt: Date?
    /// Estimated reading time in minutes (calculated from word count at 200 WPM)
    var estimatedReadingMinutes: Int?

    /// JSON-encoded [ContentBlock] for structured article rendering
    var structuredContent: Data?

    /// Local feed reference. Articles remain local-only and are linked by feed ID.
    var feedID: UUID?

    init(
        guid: String,
        title: String,
        author: String? = nil,
        publishedAt: Date,
        url: URL,
        summary: String? = nil,
        contentEncoded: String? = nil,
        feedID: UUID? = nil,
        feed: RSSFeed? = nil
    ) {
        self.id = UUID()
        self.guid = guid
        self.title = title
        self.author = author
        self.publishedAt = publishedAt
        self.url = url
        self.summary = summary
        self.contentEncoded = contentEncoded
        self.isRead = false
        self.isStarred = false
        self.isReadLater = false
        self.isDownloaded = false
        self.downloadedAt = nil
        self.cachedImagePath = nil
        self.createdAt = Date()
        self.feedID = feedID ?? feed?.id
    }

    // MARK: - Structured Content Helpers

    /// Decode stored ContentBlocks from JSON
    var contentBlocks: [ContentBlock]? {
        guard let data = structuredContent else { return nil }
        return try? JSONDecoder().decode([ContentBlock].self, from: data)
    }

    /// Encode and store ContentBlocks as JSON
    func setContentBlocks(_ blocks: [ContentBlock]) {
        self.structuredContent = try? JSONEncoder().encode(blocks)
    }

    // MARK: - AI Summary Helpers

    var keyTakeaways: [String]? {
        guard let data = aiKeyTakeaways else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    func setKeyTakeaways(_ takeaways: [String]) {
        self.aiKeyTakeaways = try? JSONEncoder().encode(takeaways)
    }

    var hasSummary: Bool {
        aiSummaryShort != nil
    }
}
