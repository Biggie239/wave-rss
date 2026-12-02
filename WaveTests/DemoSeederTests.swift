#if DEBUG
import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct DemoSeederTests {

    private func makeContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, ReadingProgress.self])
        let configuration = ModelConfiguration(
            "Tests-DemoSeeder-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return ModelContext(container)
    }

    /// Per-test suite so the sync flag never touches `.standard`.
    private func makeDefaults() -> UserDefaults {
        let suiteName = "DemoSeederTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private let contentDirectory = URL(fileURLWithPath: "/tmp/wave-demo-content", isDirectory: true)
    private var catalog: [DemoFeedSpec] { DemoSeedContent.feeds }
    private var expectedArticles: Int { catalog.reduce(0) { $0 + $1.articles.count } }

    // MARK: - Corpus

    @Test func catalogHasTheAgreedShape() {
        let articles = catalog.flatMap(\.articles)
        #expect((8...10).contains(catalog.filter { !$0.articles.isEmpty }.count))
        #expect((60...100).contains(articles.count))
        #expect(articles.filter { $0.body != nil }.count >= 12)
        #expect(articles.contains { $0.image == nil && $0.body != nil })
        #expect(articles.contains { $0.title.count > 150 })
        #expect(articles.contains { $0.isStarred })
        #expect(articles.contains { $0.isReadLater })
        #expect(articles.contains { $0.isRead } && articles.contains { !$0.isRead })
        #expect(catalog.contains { $0.articles.isEmpty && $0.folder == nil })
        #expect(catalog.contains { $0.icon == nil } && catalog.contains { $0.icon != nil })
        #expect(Set(catalog.map(\.slug)).count == catalog.count)
        for feed in catalog {
            #expect(Set(feed.articles.map(\.slug)).count == feed.articles.count, "duplicate slug in \(feed.slug)")
        }
    }

    @Test func seedsEveryFeedFolderAndArticle() throws {
        let context = try makeContext()
        let outcome = DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: contentDirectory, defaults: makeDefaults())

        #expect(outcome == .seeded(insertedFeeds: catalog.count, insertedArticles: expectedArticles))
        #expect(try context.fetchCount(FetchDescriptor<RSSFeed>()) == catalog.count)
        #expect(try context.fetchCount(FetchDescriptor<Article>()) == expectedArticles)

        let folders = try context.fetch(FetchDescriptor<Folder>())
        let expectedFolders = Set(catalog.compactMap(\.folder)).union(DemoSeedContent.emptyFolderNames)
        #expect(Set(folders.map(\.name)) == expectedFolders)
        let emptyFolder = try #require(folders.first { $0.name == DemoSeedContent.emptyFolderNames.first })
        #expect((emptyFolder.feeds ?? []).isEmpty)
        #expect(emptyFolder.sortOrder == folders.map(\.sortOrder).max())

        #expect(try context.fetchCount(FetchDescriptor<ReadingProgress>()) == 1)
    }

    @Test func unreadCountersMatchTheArticles() throws {
        let context = try makeContext()
        DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: nil, defaults: makeDefaults())

        for spec in catalog {
            let url = spec.feedURL
            let feed = try #require(try context.fetch(FetchDescriptor<RSSFeed>(predicate: #Predicate { $0.url == url })).first)
            #expect(FeedLocalUnread.count(for: feed.id, in: context) == spec.articles.filter { !$0.isRead }.count)
        }
    }

    // MARK: - Idempotency

    @Test func secondRunAddsNothing() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        let seeder = DemoSeeder(modelContext: context)
        seeder.seedIfNeeded(contentDirectory: contentDirectory, defaults: defaults)

        let second = seeder.seedIfNeeded(contentDirectory: contentDirectory, defaults: defaults)

        #expect(second == .seeded(insertedFeeds: 0, insertedArticles: 0))
        #expect(try context.fetchCount(FetchDescriptor<RSSFeed>()) == catalog.count)
        #expect(try context.fetchCount(FetchDescriptor<Article>()) == expectedArticles)
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == Set(catalog.compactMap(\.folder)).count + DemoSeedContent.emptyFolderNames.count)
        #expect(try context.fetchCount(FetchDescriptor<FeedLocalState>()) == catalog.count)
        #expect(try context.fetchCount(FetchDescriptor<ReadingProgress>()) == 1)
    }

    @Test func rerunKeepsWhatThePersonChanged() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: nil, defaults: defaults)
        let unread = try #require(try context.fetch(FetchDescriptor<Article>(predicate: #Predicate { !$0.isRead })).first)
        unread.isRead = true
        try context.save()
        let guid = unread.guid

        DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: nil, defaults: defaults)

        let reloaded = try #require(try context.fetch(FetchDescriptor<Article>(predicate: #Predicate { $0.guid == guid })).first)
        #expect(reloaded.isRead)
    }

    @Test func rerunCompletesAPartialSeed() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: nil, defaults: defaults)
        let victim = try #require(try context.fetch(FetchDescriptor<Article>()).first)
        context.delete(victim)
        try context.save()

        let outcome = DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: nil, defaults: defaults)

        #expect(outcome == .seeded(insertedFeeds: 0, insertedArticles: 1))
        #expect(try context.fetchCount(FetchDescriptor<Article>()) == expectedArticles)
    }

    // MARK: - Downloaded, summary, hosts, onboarding

    @Test func seedsOneDownloadedAndOneSummarisedArticleWithoutDuplicates() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        let seeder = DemoSeeder(modelContext: context)
        seeder.seedIfNeeded(contentDirectory: nil, defaults: defaults)
        seeder.seedIfNeeded(contentDirectory: nil, defaults: defaults)

        let downloaded = try context.fetch(FetchDescriptor<Article>(predicate: #Predicate { $0.isDownloaded == true }))
        #expect(downloaded.count == 1)
        let offline = try #require(downloaded.first)
        #expect(offline.downloadedAt != nil)
        #expect(offline.fullContent?.isEmpty == false)

        let summarised = try context.fetch(FetchDescriptor<Article>(predicate: #Predicate { $0.aiSummaryShort != nil }))
        #expect(summarised.count == 1)
        let withSummary = try #require(summarised.first)
        #expect(withSummary.hasSummary)
        #expect(withSummary.aiSummaryGeneratedAt != nil)
        #expect(withSummary.keyTakeaways?.isEmpty == false)
    }

    @Test func demoHostsUseTheReservedExampleTLD() {
        for feed in catalog {
            #expect(feed.feedURL.host()?.hasSuffix(".example") == true)
            #expect(feed.siteURL.host()?.hasSuffix(".example") == true)
            for article in feed.articles {
                #expect(feed.articleURL(for: article).host() == feed.siteURL.host())
            }
        }
    }

    @Test func skipOnboardingFinishesAsGuestNamedAdaAndIsIdempotent() throws {
        let schema = Schema([User.self])
        let configuration = ModelConfiguration(
            "Tests-DemoOnboarding-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let context = ModelContext(try ModelContainer(for: schema, configurations: [configuration]))

        #expect(DemoSeeder.completeOnboardingAsGuest(in: context))
        let user = try #require(try AccountManager(modelContext: context).loadPrimaryUser())
        #expect(user.hasCompletedOnboarding)
        #expect(user.displayName == DemoSeeder.demoDisplayName)
        #expect(user.appleUserID == nil)

        // A rename in the app survives another launch.
        user.displayName = "Grace"
        try context.save()
        #expect(DemoSeeder.completeOnboardingAsGuest(in: context))
        #expect(try context.fetchCount(FetchDescriptor<User>()) == 1)
        #expect(user.displayName == "Grace")
    }

    /// Review P2: a user who started onboarding keeps name, picture and
    /// Apple link; only the onboarding flag is set.
    @Test func skipOnboardingKeepsAnExistingUnfinishedProfile() throws {
        let schema = Schema([User.self])
        let configuration = ModelConfiguration(
            "Tests-DemoOnboardingExisting-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let context = ModelContext(try ModelContainer(for: schema, configurations: [configuration]))
        let existing = User(email: "guest@wave.local", displayName: "Grace", firebaseUID: nil)
        existing.profileImageData = Data([1, 2, 3])
        existing.appleUserID = "apple-123"
        existing.nameIsProvisional = true
        context.insert(existing)
        try context.save()

        #expect(DemoSeeder.completeOnboardingAsGuest(in: context))

        #expect(try context.fetchCount(FetchDescriptor<User>()) == 1)
        #expect(existing.hasCompletedOnboarding)
        #expect(existing.displayName == "Grace")
        #expect(existing.profileImageData == Data([1, 2, 3]))
        #expect(existing.appleUserID == "apple-123")
        #expect(existing.nameIsProvisional)
    }

    // MARK: - Sync guard

    @Test func refusesWhileICloudSyncIsEnabled() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let outcome = DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: contentDirectory, defaults: defaults)

        #expect(outcome == .refusedSyncEnabled)
        #expect(try context.fetchCount(FetchDescriptor<RSSFeed>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Article>()) == 0)
    }

    // MARK: - Local images

    @Test func imagesAndIconsPointIntoTheContentFolder() throws {
        let context = try makeContext()
        DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: contentDirectory, defaults: makeDefaults())

        let articles = try context.fetch(FetchDescriptor<Article>())
        let withImage = articles.compactMap(\.imageURL)
        #expect(withImage.count == catalog.flatMap(\.articles).filter { $0.image != nil }.count)
        #expect(withImage.allSatisfy { $0.isFileURL && $0.path.hasPrefix(contentDirectory.path + "/Images/") })

        let icons = try context.fetch(FetchDescriptor<RSSFeed>()).compactMap(\.faviconURL)
        #expect(icons.count == catalog.filter { $0.icon != nil }.count)
        #expect(icons.allSatisfy { $0.isFileURL && $0.path.hasPrefix(contentDirectory.path + "/Icons/") })
    }

    @Test func rerunRepointsImagesToTheCurrentFolder() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: nil, defaults: defaults)
        #expect(try context.fetch(FetchDescriptor<Article>()).allSatisfy { $0.imageURL == nil })

        DemoSeeder(modelContext: context).seedIfNeeded(contentDirectory: contentDirectory, defaults: defaults)

        let withImage = try context.fetch(FetchDescriptor<Article>()).compactMap(\.imageURL)
        #expect(withImage.count == catalog.flatMap(\.articles).filter { $0.image != nil }.count)
    }

    /// Every referenced file ships in the repository's DemoContent folder.
    @Test func everyReferencedFileExists() throws {
        let root = try #require(DemoSeeder.contentDirectory(arguments: [], environment: [:]))
        for name in Set(catalog.flatMap(\.articles).compactMap(\.image)) {
            #expect(FileManager.default.fileExists(atPath: root.appending(path: "Images/\(name).jpg").path), "missing image \(name)")
        }
        for name in catalog.compactMap(\.icon) {
            #expect(FileManager.default.fileExists(atPath: root.appending(path: "Icons/\(name).png").path), "missing icon \(name)")
        }
    }

    @Test func contentDirectoryPrefersEnvironmentThenArgumentThenSourceTree() {
        let exists: (String) -> Bool = { _ in true }
        let fromEnv = DemoSeeder.contentDirectory(
            arguments: ["-WAVE_DEMO_CONTENT_DIR", "/arg"],
            environment: ["WAVE_DEMO_CONTENT_DIR": "/env"],
            sourceFile: "/repo/Wave/Debug/DemoSeeder.swift",
            fileExists: exists
        )
        #expect(fromEnv?.path == "/env")

        let fromArgument = DemoSeeder.contentDirectory(
            arguments: ["-WAVE_DEMO_CONTENT_DIR", "/arg"],
            environment: [:],
            sourceFile: "/repo/Wave/Debug/DemoSeeder.swift",
            fileExists: exists
        )
        #expect(fromArgument?.path == "/arg")

        let fromSource = DemoSeeder.contentDirectory(
            arguments: [],
            environment: [:],
            sourceFile: "/repo/Wave/Debug/DemoSeeder.swift",
            fileExists: exists
        )
        #expect(fromSource?.path == "/repo/DemoContent")

        let missing = DemoSeeder.contentDirectory(
            arguments: [],
            environment: [:],
            sourceFile: "/repo/Wave/Debug/DemoSeeder.swift",
            fileExists: { _ in false }
        )
        #expect(missing == nil)
    }

    // MARK: - Reader readiness

    /// The Reader shows the structured layout only for a high-confidence
    /// parse. Each demo body must get there through the normal extractor.
    @Test(arguments: DemoSeedContent.feeds.flatMap(\.articles).filter { $0.body != nil }.map(\.slug))
    func bodyRendersStructured(slug: String) throws {
        let spec = try #require(catalog.flatMap(\.articles).first { $0.slug == slug })
        let body = try #require(spec.body)
        let blocks = ArticleExtractor().extractStructuredContent(from: body)
        let report = ContentQualityValidator().evaluateStructuredContent(blocks: blocks, fullText: body)

        #expect(report.tier == .high, "\(slug): \(report.reasons)")
        let isShortNote = blocks.count == 1
        if !isShortNote {
            #expect(blocks.contains { if case .heading = $0 { true } else { false } }, "\(slug) lacks a heading")
            #expect(blocks.contains { if case .bulletList = $0 { true } else { false } }, "\(slug) lacks a list")
            #expect(blocks.contains { if case .blockquote = $0 { true } else { false } }, "\(slug) lacks a quote")
        }
    }

    @Test func readingMinutesFollowTwoHundredWordsPerMinute() {
        let words = Array(repeating: "Wort", count: 600).joined(separator: " ")
        #expect(DemoSeeder.readingMinutes(forHTML: "<p>\(words)</p>") == 3)
        #expect(DemoSeeder.readingMinutes(forHTML: "<p>kurz</p>") == 1)
    }
}
#endif
