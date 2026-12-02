#if DEBUG
import Foundation
import SwiftData

/// DEBUG-only seeder for design audits: a small, realistic corpus with
/// German headlines, authors, structured article bodies and real photos.
/// Activated by launch-arg `WAVE_DEMO_SEED`. Never compiled into Release.
///
/// Sibling of `PerformanceSeeder` and bound by the same rules:
/// - Refuses to run while iCloud sync is enabled. `ModelContainerFactory`
///   builds the launch container from that same flag, so at launch it
///   says whether `RSSFeed`/`Folder` would land in the CloudKit-backed
///   store. Demo feeds must never reach the developer's iCloud account.
/// - Idempotent. Instead of a one-shot marker it upserts by stable keys
///   (feed URL, article GUID, folder name), so a second launch adds
///   nothing and a partially seeded store gets completed, not doubled.
///
/// Images are local `file://` URLs into `DemoContent/` at the repository
/// root, which is outside the app target and never bundled. A simulator
/// app can read the Mac's file system; on a real device the folder does
/// not exist and articles simply show no image.
///
/// Demo feeds use `https://<slug>.example/` URLs. `.example`
/// never resolves (RFC 2606), so "refresh all" reports these feeds as
/// failed and full-text extraction cannot load anything — expected.
@MainActor
final class DemoSeeder {
    nonisolated static let launchArgument = "WAVE_DEMO_SEED"
    /// With the seed: finish onboarding as a guest named `demoDisplayName`,
    /// so a fresh install lands on Start.
    nonisolated static let skipOnboardingArgument = "WAVE_DEMO_SKIP_ONBOARDING"
    nonisolated static let demoDisplayName = "Ada"
    /// Optional override for the `DemoContent` folder, as environment
    /// variable or as `-WAVE_DEMO_CONTENT_DIR <path>` launch argument.
    nonisolated static let contentDirectoryKey = "WAVE_DEMO_CONTENT_DIR"
    nonisolated static let guidPrefix = "wave-demo-"
    /// Captured here, not as a `#filePath` default argument: that would
    /// resolve to the caller's file.
    nonisolated static let sourceFilePath: String = #filePath

    enum Outcome: Equatable {
        case refusedSyncEnabled
        case seeded(insertedFeeds: Int, insertedArticles: Int)
        case failed
    }

    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    nonisolated deinit { }

    /// Launch entry point used by `WaveApp`.
    static func runFromLaunch(container: ModelContainer) {
        let directory = contentDirectory(
            arguments: ProcessInfo.processInfo.arguments,
            environment: ProcessInfo.processInfo.environment
        )
        let outcome = DemoSeeder(modelContext: ModelContext(container)).seedIfNeeded(contentDirectory: directory)
        print("[DemoSeeder] \(outcome), content: \(directory?.path ?? "none — articles without images")")

        // Never touch the account when the seed refused (iCloud sync on).
        if case .seeded = outcome, ProcessInfo.processInfo.arguments.contains(skipOnboardingArgument) {
            let skipped = completeOnboardingAsGuest(in: ModelContext(container))
            print("[DemoSeeder] skip onboarding: \(skipped ? "done" : "failed")")
        }
    }

    /// Finishes onboarding through the real account path: primary user via
    /// `AccountManager`, name via `updateProfile`, then the same flag
    /// `CompletionScreen` sets. Only a guest created here gets the demo
    /// name; an existing user keeps name, picture and Apple link (a
    /// half-finished onboarding is only marked done). No categories are
    /// seeded.
    @discardableResult
    static func completeOnboardingAsGuest(
        in context: ModelContext,
        displayName: String = demoDisplayName
    ) -> Bool {
        do {
            let manager = AccountManager(modelContext: context)
            let existing = try manager.loadPrimaryUser()
            if existing?.hasCompletedOnboarding == true { return true }
            let user = try existing ?? manager.loadOrCreatePrimaryUser()
            if existing == nil {
                try manager.updateProfile(name: displayName, imageData: nil)
            }
            user.hasCompletedOnboarding = true
            try context.save()
            return true
        } catch {
            context.rollback()
            print("[DemoSeeder] could not finish onboarding: \(error)")
            return false
        }
    }

    /// Resolves the `DemoContent` folder: explicit override first, else the
    /// folder next to this source file (valid wherever the build machine's
    /// file system is readable, i.e. the simulator). Nil if it is missing.
    nonisolated static func contentDirectory(
        arguments: [String],
        environment: [String: String],
        sourceFile: String = DemoSeeder.sourceFilePath,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL? {
        var candidates: [String] = []
        if let value = environment[contentDirectoryKey], !value.isEmpty {
            candidates.append(value)
        }
        if let index = arguments.firstIndex(of: "-\(contentDirectoryKey)"), arguments.indices.contains(index + 1) {
            candidates.append(arguments[index + 1])
        }
        // Wave/Debug/DemoSeeder.swift → repository root → DemoContent
        let repositoryRoot = URL(fileURLWithPath: sourceFile)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        candidates.append(repositoryRoot.appending(path: "DemoContent").path)

        for path in candidates where fileExists(URL(fileURLWithPath: path).appending(path: "Images").path) {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return nil
    }

    @discardableResult
    func seedIfNeeded(
        contentDirectory: URL?,
        defaults: UserDefaults = .standard,
        now: Date = Date(),
        catalog: [DemoFeedSpec] = DemoSeedContent.feeds,
        emptyFolders: [String] = DemoSeedContent.emptyFolderNames
    ) -> Outcome {
        // Same hard refusal as PerformanceSeeder: with sync on, the launch
        // container's RSSFeed/Folder configuration is CloudKit-backed.
        guard !defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) else {
            print("[DemoSeeder] iCloud sync is enabled — refusing to seed. Disable iCloud sync (Settings → Konto) and relaunch with \(Self.launchArgument).")
            return .refusedSyncEnabled
        }

        do {
            var insertedFeeds = 0
            var insertedArticles = 0
            var folders = try existingFolders()

            for (index, spec) in catalog.enumerated() {
                let feed: RSSFeed
                if let existing = try existingFeed(url: spec.feedURL) {
                    feed = existing
                } else {
                    feed = RSSFeed(title: spec.title, url: spec.feedURL, siteURL: spec.siteURL)
                    feed.feedDescription = spec.description
                    feed.sortOrder = index
                    // Suppresses the favicon fetcher; .example would fail anyway.
                    feed.faviconLastAttempt = now
                    feed.folder = spec.folder.map { folder(named: $0, in: &folders) }
                    modelContext.insert(feed)
                    insertedFeeds += 1
                }
                // Refreshed on every run so a moved checkout keeps its icons.
                if let icon = spec.icon {
                    feed.faviconURL = contentDirectory?.appending(path: "Icons/\(icon).png")
                }

                let existingArticles = try articlesByGUID(prefix: spec.guidPrefix)
                for articleSpec in spec.articles {
                    let guid = spec.guid(for: articleSpec)
                    let imageURL = articleSpec.image.flatMap { contentDirectory?.appending(path: "Images/\($0).jpg") }
                    if let existing = existingArticles[guid] {
                        existing.imageURL = imageURL
                        continue
                    }
                    let article = makeArticle(articleSpec, guid: guid, feed: feed, in: spec, now: now)
                    article.imageURL = imageURL
                    applyOfflineAndSummaryState(articleSpec, to: article, now: now)
                    modelContext.insert(article)
                    insertedArticles += 1
                    if let progress = articleSpec.readingProgress {
                        let entry = ReadingProgress(articleID: article.id, scrollPosition: progress)
                        entry.lastReadAt = now.addingTimeInterval(-articleSpec.hoursAgo * 1_800)
                        modelContext.insert(entry)
                    }
                }
            }

            // After the catalog, so the empty folder sorts last.
            for name in emptyFolders {
                _ = folder(named: name, in: &folders)
            }

            try modelContext.save()
            try recountUnread(for: catalog)
            try modelContext.save()
            return .seeded(insertedFeeds: insertedFeeds, insertedArticles: insertedArticles)
        } catch {
            modelContext.rollback()
            print("[DemoSeeder] seeding failed; part of the corpus may already be saved. Relaunch with \(Self.launchArgument) to complete it and repair unread counts: \(error)")
            return .failed
        }
    }

    // MARK: - Helpers

    private func makeArticle(_ spec: DemoArticleSpec, guid: String, feed: RSSFeed, in feedSpec: DemoFeedSpec, now: Date) -> Article {
        let article = Article(
            guid: guid,
            title: spec.title,
            author: spec.author,
            publishedAt: now.addingTimeInterval(-spec.hoursAgo * 3_600),
            url: feedSpec.articleURL(for: spec),
            summary: spec.summary,
            contentEncoded: spec.body,
            feedID: feed.id
        )
        article.fullContent = spec.body
        article.isRead = spec.isRead
        article.isStarred = spec.isStarred
        article.isReadLater = spec.isReadLater
        article.estimatedReadingMinutes = spec.body.map(Self.readingMinutes(forHTML:))
        return article
    }

    /// Mirrors the end state of `OfflineManager.downloadArticle` (flag,
    /// timestamp, stored full text) and of the reader's summary flow
    /// (`aiSummaryShort`, takeaways, timestamp). Set on insert only, so a
    /// rerun never overwrites what the person changed.
    private func applyOfflineAndSummaryState(_ spec: DemoArticleSpec, to article: Article, now: Date) {
        if spec.isDownloaded {
            article.isDownloaded = true
            article.downloadedAt = now.addingTimeInterval(-1_800)
        }
        if let summary = spec.aiSummary {
            article.aiSummaryShort = summary
            article.setKeyTakeaways(spec.aiTakeaways)
            article.aiSummaryGeneratedAt = now.addingTimeInterval(-900)
        }
    }

    /// Words at 200 per minute, the rule `Article.estimatedReadingMinutes` documents.
    nonisolated static func readingMinutes(forHTML html: String) -> Int {
        let text = html.replacing(/<[^>]+>/, with: " ")
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        return max(1, Int((Double(words) / 200).rounded()))
    }

    private func existingFolders() throws -> [String: Folder] {
        let folders = try modelContext.fetch(FetchDescriptor<Folder>())
        return Dictionary(folders.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func folder(named name: String, in folders: inout [String: Folder]) -> Folder {
        if let existing = folders[name] { return existing }
        let folder = Folder(name: name, colorHex: DemoSeedContent.folderColors[name] ?? "007AFF")
        folder.sortOrder = folders.count
        modelContext.insert(folder)
        folders[name] = folder
        return folder
    }

    private func existingFeed(url: URL) throws -> RSSFeed? {
        var descriptor = FetchDescriptor<RSSFeed>(predicate: #Predicate { $0.url == url })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func articlesByGUID(prefix: String) throws -> [String: Article] {
        let articles = try modelContext.fetch(FetchDescriptor<Article>(predicate: #Predicate { $0.guid.starts(with: prefix) }))
        return Dictionary(articles.map { ($0.guid, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Sets the denormalised local unread counter from the real article
    /// state, so a rerun or a partial earlier seed never drifts it.
    private func recountUnread(for catalog: [DemoFeedSpec]) throws {
        for spec in catalog {
            guard let feed = try existingFeed(url: spec.feedURL) else { continue }
            let feedID: UUID? = feed.id
            let unread = try modelContext.fetchCount(FetchDescriptor<Article>(
                predicate: #Predicate { $0.feedID == feedID && !$0.isRead }
            ))
            FeedLocalUnread.set(unread, for: feed.id, in: modelContext)
        }
    }
}

// MARK: - Content model

nonisolated struct DemoFeedSpec: Sendable {
    let slug: String
    let title: String
    let description: String
    let folder: String?
    let icon: String?
    let articles: [DemoArticleSpec]

    var feedURL: URL { URL(string: "https://\(slug).example/feed.xml")! }
    var siteURL: URL { URL(string: "https://\(slug).example/")! }
    var guidPrefix: String { "\(DemoSeeder.guidPrefix)\(slug)-" }

    func guid(for article: DemoArticleSpec) -> String { guidPrefix + article.slug }

    func articleURL(for article: DemoArticleSpec) -> URL {
        URL(string: "https://\(slug).example/artikel/\(article.slug)")!
    }
}

nonisolated struct DemoArticleSpec: Sendable {
    let slug: String
    let title: String
    let author: String?
    let hoursAgo: Double
    let summary: String
    var image: String?
    var body: String?
    var isRead = false
    var isStarred = false
    var isReadLater = false
    /// Shown in Gespeichert → Downloads (needs `body`, as offline text).
    var isDownloaded = false
    /// Short AI summary as the app stores it after generating one.
    var aiSummary: String?
    var aiTakeaways: [String] = []
    /// Scroll position for the Home "Weiterlesen" row, 0…1.
    var readingProgress: Double?
}
#endif
