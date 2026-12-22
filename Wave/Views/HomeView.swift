import SwiftUI
import SwiftData
import UIKit
import os
import os.signpost

enum HomeReadFilter: String, CaseIterable {
    case unread
    case all

    var title: String {
        switch self {
        case .unread: return String(localized: "Ungelesen")
        case .all: return String(localized: "Alle")
        }
    }

    static func includes(isRead: Bool, for filter: HomeReadFilter) -> Bool {
        switch filter {
        case .unread:
            return !isRead
        case .all:
            return true
        }
    }
}

/// Chart link in the home header. Keeps the title while it fits on one line;
/// drops to the icon once the middle column is too narrow for the word (F-017 follow-up).
/// `iconOnly` is the iPad toolbar form: a plain system bar glyph, because the
/// title's ideal width otherwise stretches the shared glass capsule.
private struct HomeReadingActivityLink: View {
    var fontFamily: ReaderFontFamily
    var iconOnly = false
    @Environment(\.iPadArticleSelection) private var articleSelection
    @Environment(\.iPadReadingInsights) private var readingInsights

    var body: some View {
        if let readingInsights, iconOnly {
            // Default bar button style, so the glyph takes the bar's tint and size.
            Button(String(localized: "Leseaktivität"), systemImage: "chart.bar") {
                articleSelection?.clear()
                readingInsights.present()
            }
        } else if let readingInsights {
            Button {
                articleSelection?.clear()
                readingInsights.present()
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Leseaktivität"))
        } else if iconOnly {
            // Phone bar (iOS 26+, B-079): a system bar link, so the glyph
            // has bar size instead of the larger in-list chart symbol.
            NavigationLink {
                ReadingInsightsView()
            } label: {
                Label(String(localized: "Leseaktivität"), systemImage: "chart.bar")
            }
        } else {
            HiddenIndicatorDestinationLink {
                ReadingInsightsView()
            } label: {
                label
            }
            .accessibilityLabel(String(localized: "Leseaktivität"))
        }
    }

    @ViewBuilder
    private var label: some View {
        if iconOnly {
            Image(systemName: "chart.bar.fill")
        } else {
            fittingLabel
        }
    }

    private var fittingLabel: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                Image(systemName: "chart.bar.fill")
                Text(String(localized: "Leseaktivität"))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)

            Image(systemName: "chart.bar.fill")
        }
        .chromeFont(fontFamily, size: 13, weight: .medium)
        .foregroundStyle(DesignTokens.Colors.accent)
    }
}

struct HomeView: View {
    var scrollToTopTrigger: UUID = UUID()
    @Environment(\.tabBarVisibility) private var isTabBarVisible
    @Environment(\.wavePadSplitShell) private var padSplitShell
    @Environment(\.modelContext) private var modelContext
    @Query private var users: [User]
    @Query private var feeds: [RSSFeed]
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query private var feedLocalStates: [FeedLocalState]
    @Query(sort: \ReadingProgress.lastReadAt, order: .reverse) private var allReadingProgress: [ReadingProgress]

    // Paginated article loading state
    @State private var articles: [Article] = []
    @State private var isLoadingMore = false
    @State private var hasMoreArticles = true
    @State private var totalUnreadCount = 0
    /// Offset into the *raw* SwiftData result stream (before any
    /// display-time shrinking). Tracked separately from
    /// `articles.count` because two effects can shrink a page after
    /// the fetch:
    /// - `showInHome = false` feeds get hidden post-fetch
    /// - display-time dedup (PR #7) collapses duplicates across feeds
    /// Using this raw offset for pagination avoids re-reading the
    /// same DB rows or leaving gaps when the user scrolls.
    @State private var rawFetchOffset = 0
    /// True once the reader pulled a further page into the list. Not derivable
    /// from `rawFetchOffset`, which also counts hidden rows of the first fetch.
    @State private var hasLoadedAdditionalPage = false

    /// Ready-to-append next page (fetched after scroll yields / near end).
    @State private var prefetchedPage: HomePage?
    @State private var prefetchTask: Task<Void, Never>?
    /// Feed lookup rebuilt when `feeds` change — not on every body pass.
    @State private var cachedFeedByID: [UUID: RSSFeed] = [:]

    // Cached unique feeds (only recalculated when articles change)
    @State private var cachedUniqueFeeds: [RSSFeed] = []

    @State private var feedManager: FeedManager?
    @State private var isRefreshing = false
    @State private var showRefreshSuccess = false
    @State private var refreshToastMessage: String = String(localized: "Aktualisiert")
    @State private var refreshToastIsError = false
    @State private var selectedSourceFilter: HomeSourceFilter = .all
    @Environment(DailyDigestPresentation.self) private var dailyDigestPresentation: DailyDigestPresentation?
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @AppStorage(Constants.UserDefaultsKeys.articleListDensity) private var density: ArticleListDensity = .comfortable
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(Constants.UserDefaultsKeys.homeSortOrder) private var sortOrderRaw: String = ArticleSortOrder.newest.rawValue
    private var sortOrder: ArticleSortOrder {
        get { ArticleSortOrder(rawValue: sortOrderRaw) ?? .newest }
        nonmutating set { sortOrderRaw = newValue.rawValue }
    }
    @Namespace private var homeGlassNamespace
    @AppStorage(Constants.UserDefaultsKeys.homeReadFilter) private var readFilterRawValue: String = HomeReadFilter.unread.rawValue

    private let pageSize = 50

    private var currentUser: User? { AccountManager.primaryUser(from: users) }
    private var displayName: String { currentUser?.displayName ?? "Reader" }
    private var readFilter: HomeReadFilter {
        get { HomeReadFilter(rawValue: readFilterRawValue) ?? .unread }
        set { readFilterRawValue = newValue.rawValue }
    }

    // MARK: - Performance Optimization: Cached Reading Progress

    /// Cached reading progress dictionary — rebuilt on data load, not every render
    @State private var cachedProgressDict: [UUID: ReadingProgress] = [:]

    /// Materialized continue-reading list — rebuilt via `rebuildContinueReading()`
    /// whenever `allReadingProgress` or `articles` change, not on every body pass.
    @State private var continueReadingArticles: [(article: Article, progress: ReadingProgress)] = []

    /// Value fingerprint for `onChange` — see `HomeOnChangeFingerprints`.
    private var progressChangeKey: Int {
        HomeOnChangeFingerprints.progressChangeKey(from: allReadingProgress)
    }

    /// Unread total over home feeds. Changes when a background fetch stores
    /// new articles, which the manually materialized list would otherwise miss.
    private var homeUnreadSignal: Int {
        HomeUnreadCountAggregator.homeFeedSum(
            feeds: feeds,
            unreadCounts: FeedLocalUnread.countsByFeedID(feedLocalStates)
        )
    }

    private var isSeedingInitialFeeds: Bool { InitialFeedSeeding.shared.isRunning }

    /// Feed visibility fingerprint — see `HomeOnChangeFingerprints`.
    private var feedVisibilityChangeKey: Int {
        HomeOnChangeFingerprints.feedVisibilityChangeKey(from: feeds)
    }

    /// Rebuild the materialized continue-reading list. Called from `loadInitialData`,
    /// `onChange(of: progressChangeKey)`, and whenever the article list changes.
    private func rebuildContinueReading() {
        let inProgressEntries = allReadingProgress.filter { $0.isInProgress }
        continueReadingArticles = inProgressEntries.prefix(5).compactMap { progress in
            guard let article = fetchArticleByID(progress.articleID) else { return nil }
            return (article: article, progress: progress)
        }
    }

    /// Fetch a single article by ID using targeted FetchDescriptor
    private func fetchArticleByID(_ id: UUID) -> Article? {
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    /// Get reading progress for a specific article — O(1) cached dictionary lookup
    private func getReadingProgress(for article: Article) -> Double? {
        cachedProgressDict[article.id]?.scrollPosition
    }

    private var profileImage: Image? {
        guard let data = currentUser?.profileImageData,
              let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
    }

    /// `barGlyph` is the iPad toolbar form: the bar's glass already draws the
    /// circle, so the plain system glyph replaces the oversized circled one.
    private func homeMenuButton(barGlyph: Bool = false) -> some View {
        Menu {
            ArticleListDensityMenu()

            Divider()

            Menu {
                ForEach(ArticleSortOrder.allCases, id: \.self) { order in
                    Button {
                        sortOrder = order
                        applySorting()
                    } label: {
                        HStack {
                            Label(order.displayName, systemImage: order.icon)
                            if sortOrder == order {
                                Spacer()
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Label("Sortieren", systemImage: "arrow.up.arrow.down")
            }

            Divider()

            Button {
                Task { await refreshAllFeeds() }
            } label: {
                Label("Aktualisieren", systemImage: "arrow.clockwise")
            }

            Divider()

            Button {
                Task { await markAllAsRead() }
            } label: {
                Label("Alle als gelesen markieren", systemImage: "envelope.open.fill")
            }
            .disabled(articles.isEmpty)
        } label: {
            if barGlyph {
                Image(systemName: "ellipsis")
            } else {
                Image(systemName: "ellipsis.circle")
                    .font(.title2)
                    .foregroundStyle(.primary)
            }
        }
        .accessibilityLabel(String(localized: "Weitere Optionen"))
        .accessibilityHint(String(localized: "Darstellung, Sortieren, aktualisieren und alle als gelesen markieren"))
    }

    /// Opens the Daily Digest (B-087). `barGlyph` is the bar form; the
    /// in-list header on iOS 18.6 uses the larger glyph of its neighbours.
    @ViewBuilder
    private func dailyDigestButton(barGlyph: Bool = false) -> some View {
        if barGlyph {
            Button(String(localized: "Daily Digest"), systemImage: "newspaper") {
                dailyDigestPresentation?.isPresented = true
            }
            .accessibilityIdentifier("home.dailyDigestButton")
        } else {
            Button {
                dailyDigestPresentation?.isPresented = true
            } label: {
                Image(systemName: "newspaper")
                    .font(.title2)
                    .foregroundStyle(DesignTokens.Colors.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Daily Digest"))
            .accessibilityIdentifier("home.dailyDigestButton")
        }
    }

    /// Articles read in the Daily Digest leave the unread list, the same
    /// way they do after returning from the reader.
    private func syncAfterDailyDigest() {
        if readFilter == .unread {
            withAnimation {
                articles.removeAll { $0.isRead }
            }
        }
        totalUnreadCount = fetchTotalUnreadCount()
        if !articles.isEmpty {
            rebuildContinueReading()
        }
    }

    /// iOS 26+: greeting and actions live in the navigation bar on every
    /// device, so the first article starts higher (B-079). iOS 18.6 phone
    /// keeps the header in the list; the iPad always used the bar (B-004).
    private var usesInlineHomeHeader: Bool {
        if #available(iOS 26.0, *) { return false }
        return !padSplitShell
    }

    /// iOS 26+ only (B-079); iOS 18.6 keeps feed choice and read filter
    /// as two rows.
    private var usesSharedFilterRow: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    /// First visible row of the header section; it carries the scroll-to-top anchor.
    private var firstHomeHeaderRow: HomeTopAnchor.Row {
        HomeTopAnchor.firstRow(showsWelcome: usesInlineHomeHeader, showsFeedFilter: !cachedUniqueFeeds.isEmpty)
    }

    @ViewBuilder
    private func homeWelcomeIdentity(
        avatarSize: CGFloat,
        greetingSize: CGFloat,
        nameSize: CGFloat,
        nameSpacing: CGFloat,
        avatarSpacing: CGFloat = 10,
        insets: EdgeInsets = EdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4)
    ) -> some View {
        HStack(spacing: avatarSpacing) {
            Group {
                if let image = profileImage {
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: avatarSize, height: avatarSize)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .frame(width: avatarSize, height: avatarSize)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: nameSpacing) {
                // Fixed sizes: this sits at its natural width in a bar shared
                // with the actions, where scaled text would push out of view.
                Text("Willkommen zurück,")
                    .font(Font(fontFamily.designUIFont(size: greetingSize)))
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                Text(displayName)
                    .font(Font(fontFamily.designUIFont(size: nameSize, weight: .bold)))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityElement(children: .combine)
        }
        .padding(insets)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var homeWelcomeActions: some View {
        // Capped so large text leaves room for the fixed greeting beside them.
        Group {
            dailyDigestButton()
            HomeReadingActivityLink(fontFamily: fontFamily)
            homeMenuButton()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// iPad: the bar's glass capsule has a fixed height. Avatar and both text
    /// lines are sized to leave air inside it instead of touching its edge.
    @ToolbarContentBuilder
    private var padHomeToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            homeWelcomeIdentity(
                avatarSize: 32,
                greetingSize: 12,
                nameSize: 15,
                nameSpacing: 0,
                avatarSpacing: 8,
                insets: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 8)
            )
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            dailyDigestButton(barGlyph: true)
            HomeReadingActivityLink(fontFamily: fontFamily, iconOnly: true)
            homeMenuButton(barGlyph: true)
        }
    }

    private var homeWelcomeHeader: some View {
        HStack(spacing: 14) {
            homeWelcomeIdentity(avatarSize: 56, greetingSize: 15, nameSize: 26, nameSpacing: 2)
            Spacer(minLength: 8)
            homeWelcomeActions
        }
    }

    /// Result of a single page fetch. Two shrinking effects can fire
    /// after the raw SwiftData read — `showInHome = false` feeds get
    /// hidden, and cross-feed dedup (PR #7) collapses duplicates. The
    /// three fields track everything callers need:
    /// - `articles`: visible + deduped, ready to render
    /// - `rawConsumed`: raw rows the page-internal loop read (caller
    ///   advances its cursor by this to skip already-considered rows)
    /// - `sourceMaybeHasMore`: pre-dedup signal — true if the
    ///   visibility-filtered page hit `pageSize` (so the underlying
    ///   stream might have more), false if the source was exhausted
    private struct HomePage {
        let articles: [Article]
        let rawConsumed: Int
        let sourceMaybeHasMore: Bool
    }

    /// Fetch articles with pagination from database. The `sortOrder`
    /// flows directly into the descriptor so paging stays consistent
    /// with the user's choice — pre-fix, a `.oldest` selection only
    /// re-sorted the already-loaded 50 items in memory, which produced
    /// "newest-50 reversed" instead of globally-oldest. Same trap
    /// applied to `.title`. Now SwiftData does the work.
    ///
    /// Page-internal fetch: keeps drawing chunks from SwiftData until
    /// `pageSize` *visible* articles are collected (or the source is
    /// exhausted), then applies cross-feed dedup to collapse the
    /// remaining duplicates. The previous implementation applied
    /// `fetchOffset` before in-memory `showInHome` filtering, which
    /// produced underfilled pages and skipped articles whenever feeds
    /// were hidden from Home. For per-feed mode the predicate is exact
    /// and duplicates only happen cross-feed, so neither loop nor dedup
    /// are needed.
    private func fetchArticles(
        rawOffset: Int = 0,
        sourceFilter: HomeSourceFilter = .all,
        readFilter: HomeReadFilter
    ) -> HomePage {
        let showOnlyUnread = readFilter == .unread
        let sort = sortOrder.sortDescriptors

        // Per-feed: predicate is exact, no in-memory filter needed.
        if case .feed(let feedID) = sourceFilter {
            var descriptor: FetchDescriptor<Article>
            if showOnlyUnread {
                descriptor = FetchDescriptor<Article>(
                    predicate: #Predicate<Article> { !$0.isRead && $0.feedID == feedID },
                    sortBy: sort
                )
            } else {
                descriptor = FetchDescriptor<Article>(
                    predicate: #Predicate<Article> { $0.feedID == feedID },
                    sortBy: sort
                )
            }
            descriptor.fetchLimit = pageSize
            descriptor.fetchOffset = rawOffset
            applyHomeListFetchBudget(&descriptor)
            let results = (try? modelContext.fetch(descriptor)) ?? []
            return HomePage(
                articles: results,
                rawConsumed: results.count,
                sourceMaybeHasMore: results.count == pageSize
            )
        }

        // Default (multi-feed Home) or folder scope: page internally over the
        // unfiltered stream until we've collected `pageSize` visible articles.
        let chunk = pageSize * 2

        let feedByIDSnapshot = cachedFeedByID.isEmpty
            ? Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0) })
            : cachedFeedByID

        let result = HomePagination.collectVisible(
            pageSize: pageSize,
            fetchChunk: { localOffset in
                var descriptor: FetchDescriptor<Article>
                if showOnlyUnread {
                    descriptor = FetchDescriptor<Article>(
                        predicate: #Predicate<Article> { !$0.isRead },
                        sortBy: sort
                    )
                } else {
                    descriptor = FetchDescriptor<Article>(sortBy: sort)
                }
                descriptor.fetchLimit = chunk
                descriptor.fetchOffset = rawOffset + localOffset
                applyHomeListFetchBudget(&descriptor)
                return (try? self.modelContext.fetch(descriptor)) ?? []
            },
            isVisible: { article in
                let feed = article.feedID.flatMap { feedByIDSnapshot[$0] }
                return sourceFilter.isArticleVisible(articleFeedID: article.feedID, feed: feed)
            }
        )

        let sourceMaybeHasMore = result.articles.count == pageSize
        return HomePage(
            articles: deduplicate(result.articles),
            rawConsumed: result.rawConsumed,
            sourceMaybeHasMore: sourceMaybeHasMore
        )
    }

    /// Belt-and-braces second pass: even after the cross-feed dedup landed at
    /// ingest, installs that already accumulated duplicates rely on the
    /// `DuplicateArticleBackfillManager` to clean up. Until that completes
    /// (and as a permanent safety net) we also collapse duplicates on the
    /// way to the screen so the user never sees two cards for the same
    /// story.
    private func deduplicate(_ articles: [Article]) -> [Article] {
        var seen = Set<String>()
        seen.reserveCapacity(articles.count)
        var unique: [Article] = []
        unique.reserveCapacity(articles.count)
        for article in articles {
            let key = ArticleDedupKey.key(guid: article.guid, url: article.url, title: article.title)
            if seen.insert(key).inserted {
                unique.append(article)
            }
        }
        return unique
    }

    /// Fetch total unread count for display (only from feeds with showInHome enabled).
    ///
    /// Sums local `FeedLocalState.unreadCount` over visible feeds (denormalised
    /// counter kept honest by `UnreadCountService.reconcileUnreadCount`
    /// after every refresh + per-mutation deltas on
    /// `markAsRead`/batch/all paths) and adds a tight `fetchCount`
    /// for orphan unread articles (`feedID == nil`) so semantics stay
    /// byte-identical with the legacy "guard let feedID else { return
    /// true }" branch. Replaces a full unread-`Article` materialisation
    /// that ran on every `loadInitialData()`.
    private func fetchTotalUnreadCount() -> Int {
        let signpostID = PerformanceSignpost.signposter.makeSignpostID()
        let state = PerformanceSignpost.signposter.beginInterval("HomeUnreadCount", id: signpostID)
        defer { PerformanceSignpost.signposter.endInterval("HomeUnreadCount", state) }

        let homeFeedSum = HomeUnreadCountAggregator.homeFeedSum(
            feeds: feeds,
            unreadCounts: FeedLocalUnread.countsByFeedID(feedLocalStates)
        )

        let orphanDescriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { !$0.isRead && $0.feedID == nil }
        )
        let orphanCount = (try? modelContext.fetchCount(orphanDescriptor)) ?? 0
        return homeFeedSum + orphanCount
    }

    /// Card/list columns only — omit `fullContent` / `contentEncoded` /
    /// structured + AI blobs so Home pagination does not hitch on seed-
    /// sized payloads (2026-09 perf audit P0). Reader faults missing
    /// properties on open.
    private func applyHomeListFetchBudget(_ descriptor: inout FetchDescriptor<Article>) {
        descriptor.limitToListProperties()
    }

    private func refreshFeedLookupCache() {
        cachedFeedByID = Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0) })
    }

    private func invalidateArticlePrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchedPage = nil
    }

    /// Warm the next page after the current scroll frame so hitting the
    /// list end usually appends from memory instead of a sync DB walk.
    private func scheduleArticlePrefetch() {
        guard hasMoreArticles, prefetchedPage == nil, !isLoadingMore else { return }
        let offset = rawFetchOffset
        let source = selectedSourceFilter
        let filter = readFilter
        prefetchTask?.cancel()
        prefetchTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            guard hasMoreArticles, prefetchedPage == nil, !isLoadingMore else { return }
            guard rawFetchOffset == offset,
                  selectedSourceFilter == source,
                  readFilter == filter else { return }
            let page = fetchArticles(rawOffset: offset, sourceFilter: source, readFilter: filter)
            guard !Task.isCancelled else { return }
            guard rawFetchOffset == offset,
                  selectedSourceFilter == source,
                  readFilter == filter else { return }
            prefetchedPage = page
        }
    }

    private func updateUniqueFeedsCache() {
        refreshFeedLookupCache()
        cachedUniqueFeeds = feeds.filter { $0.showInHome }
            .sorted { $0.title < $1.title }
        let previous = selectedSourceFilter
        let sanitized = HomeSourceFilter.sanitized(
            selectedSourceFilter,
            feeds: feeds,
            folders: folders
        )
        if sanitized != previous {
            selectedSourceFilter = sanitized
            reloadWithCurrentFilters()
        }
    }

    /// Prefetch images for upcoming articles
    private func prefetchImages(for upcomingArticles: [Article]) {
        let urls = upcomingArticles.prefix(5).compactMap { $0.imageURL }
        for url in urls {
            URLSession.shared.dataTask(with: url) { _, _, _ in }.resume()
        }
    }

    /// Load initial data
    private func loadInitialData() {
        invalidateArticlePrefetch()
        refreshFeedLookupCache()
        let page = fetchArticles(
            rawOffset: 0,
            sourceFilter: selectedSourceFilter,
            readFilter: readFilter
        )
        articles = page.articles
        rawFetchOffset = page.rawConsumed
        hasLoadedAdditionalPage = false
        totalUnreadCount = fetchTotalUnreadCount()
        hasMoreArticles = page.sourceMaybeHasMore
        updateUniqueFeedsCache()
        // Rebuild reading progress cache and continue-reading list
        cachedProgressDict = Dictionary(uniqueKeysWithValues: allReadingProgress.map { ($0.articleID, $0) })
        rebuildContinueReading()
        // Prefetch next batch images
        if articles.count > 10 {
            prefetchImages(for: Array(articles.suffix(10)))
        }
        scheduleArticlePrefetch()
    }

    /// Load more articles (infinite scroll)
    private func loadMoreArticles() {
        guard !isLoadingMore && hasMoreArticles else { return }
        isLoadingMore = true

        let page: HomePage
        if let ready = prefetchedPage {
            prefetchedPage = nil
            page = ready
        } else {
            page = fetchArticles(
                rawOffset: rawFetchOffset,
                sourceFilter: selectedSourceFilter,
                readFilter: readFilter
            )
        }

        // Cross-page dedup: in-page dedup inside `fetchArticles` only
        // collapses duplicates within the current page. An article from
        // page 1 can still appear in page 2's results (different feeds,
        // same canonical URL) — filter those out here. Belt-and-braces
        // alongside the ingest-time dedup + the one-shot
        // `DuplicateArticleBackfillManager` cleanup.
        var seen = Set(articles.map {
            ArticleDedupKey.key(guid: $0.guid, url: $0.url, title: $0.title)
        })
        let appended = page.articles.filter { article in
            seen.insert(
                ArticleDedupKey.key(guid: article.guid, url: article.url, title: article.title)
            ).inserted
        }
        articles.append(contentsOf: appended)
        rawFetchOffset += page.rawConsumed
        hasLoadedAdditionalPage = true
        hasMoreArticles = page.sourceMaybeHasMore
        isLoadingMore = false

        // Prefetch images for new articles
        prefetchImages(for: appended)
        scheduleArticlePrefetch()
    }

    /// Reset and reload when filter changes
    private func reloadWithCurrentFilters() {
        invalidateArticlePrefetch()
        articles = []
        rawFetchOffset = 0
        hasMoreArticles = true
        loadInitialData()
    }

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollViewReader { proxy in
                List {
                    // Continue Reading Section
                    if !continueReadingArticles.isEmpty {
                        Section {
                            ForEach(continueReadingArticles.prefix(3), id: \.article.id) { item in
                                ArticleRowNavigation(article: item.article) {
                                    ContinueReadingCard(
                                        article: item.article,
                                        progress: item.progress,
                                        feedTitle: item.article.feedID.flatMap { cachedFeedByID[$0]?.title }
                                    )
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            }
                        } header: {
                            Text("Weiterlesen")
                                .chromeFont(fontFamily, size: 18, weight: .semibold)
                                .foregroundStyle(.primary)
                                .textCase(nil)
                                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                        }
                    }

                    // Welcome Header & Filters Section
                    Section {
                        // The scroll-to-top anchor rides on the first real row. A
                        // separate zero-height anchor row still took the list's
                        // minimum row height and left an empty band above the
                        // welcome row (phone, B-053) and the filter (iPad, B-052).

                        // Phone: welcome row in the list. iPad: same row lives in
                        // the navigation bar (see toolbar) so the empty bar gap
                        // above the header goes away while the sidebar toggle stays.
                        if usesInlineHomeHeader {
                            homeWelcomeHeader
                                .id(HomeTopAnchor.id(for: .welcome, first: firstHomeHeaderRow))
                        }

                        // iOS 26+: feed choice and read filter share one row
                        // (B-079) and stack when they no longer fit. iOS 18.6
                        // keeps its two rows.
                        if usesSharedFilterRow {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 12) {
                                    if !cachedUniqueFeeds.isEmpty {
                                        homeFeedFilterControl
                                    }
                                    readFilterPicker
                                        .frame(maxWidth: 220)
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    if !cachedUniqueFeeds.isEmpty {
                                        homeFeedFilterControl
                                    }
                                    readFilterPicker
                                }
                            }
                            .id(HomeTopAnchor.id(
                                for: cachedUniqueFeeds.isEmpty ? .readFilter : .feedFilter,
                                first: firstHomeHeaderRow
                            ))
                        } else {
                            if !cachedUniqueFeeds.isEmpty {
                                homeFeedFilterControl
                                    .id(HomeTopAnchor.id(for: .feedFilter, first: firstHomeHeaderRow))
                            }

                            readFilterPicker
                                .id(HomeTopAnchor.id(for: .readFilter, first: firstHomeHeaderRow))
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: usesInlineHomeHeader ? 4 : 0,
                        leading: 16,
                        bottom: 4,
                        trailing: 16
                    ))

                    // Articles Section
                    if articles.isEmpty && !isLoadingMore {
                        Section {
                            HomeEmptyState(
                                isSeedingInitialFeeds: isSeedingInitialFeeds,
                                readFilter: readFilter,
                                fontFamily: fontFamily
                            )
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } else {
                        Section {
                            ForEach(articles) { article in
                                ArticleRowNavigation(article: article) {
                                    ArticleCardView(
                                        article: article,
                                        readingProgress: getReadingProgress(for: article),
                                        feedTitle: article.feedID.flatMap { cachedFeedByID[$0]?.title },
                                        density: density,
                                        dynamicTypeSize: dynamicTypeSize
                                    )
                                    .equatable()
                                }
                                .articleSwipeActions(article: article, feedManager: feedManager)
                                .contextMenu {
                                    let aboveTargets = unreadDirectionalTargets(in: articles, around: article.id, direction: .above)
                                    let belowTargets = unreadDirectionalTargets(in: articles, around: article.id, direction: .below)

                                    Button {
                                        markArticlesAsRead([article])
                                    } label: {
                                        Label("Als gelesen markieren", systemImage: "envelope.open")
                                    }

                                    Button {
                                        markArticlesAsRead(aboveTargets)
                                    } label: {
                                        Label("Alle darüber als gelesen markieren", systemImage: "arrow.up.to.line")
                                    }
                                    .disabled(aboveTargets.isEmpty)

                                    Button {
                                        markArticlesAsRead(belowTargets)
                                    } label: {
                                        Label("Alle darunter als gelesen markieren", systemImage: "arrow.down.to.line")
                                    }
                                    .disabled(belowTargets.isEmpty)

                                    Button {
                                        try? feedManager?.toggleStar(article)
                                    } label: {
                                        Label(
                                            article.isStarred ? "Favorit entfernen" : "Favorit hinzufügen",
                                            systemImage: article.isStarred ? "star.slash" : "star.fill"
                                        )
                                    }

                                    Button {
                                        try? feedManager?.toggleReadLater(article)
                                    } label: {
                                        Label(
                                            article.isReadLater ? "Aus Später lesen entfernen" : "Später lesen",
                                            systemImage: article.isReadLater ? "bookmark.slash" : "bookmark"
                                        )
                                    }
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 16))
                                // Infinite scroll: warm next page near the end;
                                // append on last row without blocking this appear.
                                .onAppear {
                                    if let index = articles.firstIndex(where: { $0.id == article.id }),
                                       index >= max(articles.count - 10, 0) {
                                        scheduleArticlePrefetch()
                                    }
                                    if article.id == articles.last?.id && hasMoreArticles {
                                        Task { @MainActor in
                                            loadMoreArticles()
                                        }
                                    }
                                }
                            }

                            // Loading indicator for infinite scroll
                            if isLoadingMore {
                                ProgressView()
                                    .padding(.vertical, 16)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            } else if hasMoreArticles {
                                Button {
                                    loadMoreArticles()
                                } label: {
                                    HStack {
                                        Text("Weitere Artikel laden")
                                        Image(systemName: "arrow.down.circle")
                                    }
                                    .chromeFont(fontFamily, size: 14, weight: .medium)
                                    .foregroundStyle(DesignTokens.Colors.accent)
                                    .padding(.vertical, 12)
                                    .frame(maxWidth: .infinity)
                                    .glassCard(padding: false)
                                }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .accessibilityIdentifier("home.root")
                .scrollContentBackground(.hidden)
                .modifier(SoftTopScrollEdgeEffect())
                .contentMargins(.bottom, 80)
                .onChange(of: scrollToTopTrigger) { _, _ in
                    withAnimation {
                        proxy.scrollTo(HomeTopAnchor.scrollTarget, anchor: .top)
                    }
                }
                .refreshable {
                    await refreshAllFeeds()
                }
            }
        }
        .trackScrollDirection(isTabBarVisible: isTabBarVisible)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(usesInlineHomeHeader ? .hidden : .visible, for: .navigationBar)
        .toolbar {
            if !usesInlineHomeHeader {
                padHomeToolbar
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .onChange(of: dailyDigestPresentation?.dismissalCount) { _, _ in
            syncAfterDailyDigest()
        }
        // Refresh success toast overlay
        .overlay(alignment: .top) {
            if showRefreshSuccess {
                HStack(spacing: 8) {
                    Image(systemName: refreshToastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(refreshToastIsError ? .orange : .green)
                    Text(refreshToastMessage)
                        .chromeFont(fontFamily, size: 14, weight: .medium)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .waveLiquidGlass(tier: .control, shape: Capsule())
                .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
                .transition(.move(edge: .top).combined(with: .opacity))
                .padding(.top, 8)
                .animation(DesignTokens.LiquidGlass.iconSwapAnimation, value: refreshToastIsError)
            }
        }
        .onAppear {
            PerformanceSignpost.endColdLaunchIfNeeded()
            if feedManager == nil {
                feedManager = FeedManager(modelContext: modelContext)
            }
            refreshFeedLookupCache()
            // Load initial data on first appear
            if articles.isEmpty {
                loadInitialData()
            } else if readFilter == .unread {
                // Remove articles that were read while in ReaderView
                withAnimation {
                    articles.removeAll { $0.isRead }
                }
                totalUnreadCount = articles.count
            }
            // Rebuild on every appear: an article in the materialized list may
            // have been deleted/pruned without its ReadingProgress row changing
            // (e.g. pruneOldArticles), so progressChangeKey alone won't catch it
            // (Codex P2 round 4, PR #37).
            if !articles.isEmpty {
                rebuildContinueReading()
            }
        }
        .onChange(of: feedVisibilityChangeKey) { _, _ in
            refreshFeedLookupCache()
            updateUniqueFeedsCache()
        }
        .onChange(of: readFilterRawValue) { _, _ in
            reloadWithCurrentFilters()
        }
        .onChange(of: homeUnreadSignal) { previous, current in
            if HomeBackgroundArrivalReload.shouldReloadEmptyList(
                listIsEmpty: articles.isEmpty,
                isLoadingMore: isLoadingMore,
                previousUnread: previous,
                currentUnread: current
            ) {
                loadInitialData()
            }
        }
        .onChange(of: isSeedingInitialFeeds) { wasSeeding, isSeeding in
            if HomeBackgroundArrivalReload.shouldReloadAfterSeeding(
                wasSeeding: wasSeeding,
                isSeeding: isSeeding,
                hasLoadedAdditionalPage: hasLoadedAdditionalPage
            ) {
                reloadWithCurrentFilters()
            }
        }
        .onChange(of: progressChangeKey) { _, _ in
            rebuildContinueReading()
        }
    }

    private var readFilterPicker: some View {
        Picker("Lese-Filter", selection: $readFilterRawValue) {
            ForEach(HomeReadFilter.allCases, id: \.self) { filter in
                Text(filter.title).tag(filter.rawValue)
            }
        }
        .pickerStyle(.segmented)
    }

    private var homeFeedFilterControl: some View {
        HomeFeedFilterControl(
            selectedSourceFilter: $selectedSourceFilter,
            foldersWithFeeds: HomeSourceFilter.foldersWithFeeds(folders: folders, feeds: feeds),
            homeFeeds: cachedUniqueFeeds,
            fontFamily: fontFamily,
            glassNamespace: homeGlassNamespace,
            onChange: reloadWithCurrentFilters
        )
    }

    private func refreshAllFeeds() async {
        guard let feedManager else { return }
        isRefreshing = true
        let result = await feedManager.refreshAllFeedsWithResult(feeds: feeds)
        isRefreshing = false
        // Allow OG retry for cards that failed earlier this session.
        ArticleOGImageResolver.shared.resetAttempts()
        // Reload articles after refresh
        reloadWithCurrentFilters()

        // Show success indicator
        if result.total == 0 {
            refreshToastIsError = false
            refreshToastMessage = String(localized: "Keine Feeds zum Aktualisieren")
        } else if result.failed == 0 {
            refreshToastIsError = false
            refreshToastMessage = String(localized: "Alle Feeds aktualisiert")
        } else if result.succeeded > 0 {
            refreshToastIsError = true
            refreshToastMessage = String(localized: "\(result.succeeded)/\(result.total) Feeds aktualisiert")
        } else {
            refreshToastIsError = true
            refreshToastMessage = String(localized: "Aktualisierung fehlgeschlagen")
        }

        withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
            showRefreshSuccess = true
        }

        // Haptic feedback
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(refreshToastIsError ? .warning : .success)

        // Auto-hide toast after 2 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                showRefreshSuccess = false
            }
        }
    }

    private func markArticlesAsRead(_ targets: [Article]) {
        guard let feedManager, !targets.isEmpty else { return }

        let changedCount = (try? feedManager.markAsReadBatch(targets)) ?? 0
        guard changedCount > 0 else { return }

        totalUnreadCount = max(0, totalUnreadCount - changedCount)
        if readFilter == .unread {
            let targetIDs = Set(targets.map(\.id))
            withAnimation {
                articles.removeAll { targetIDs.contains($0.id) }
            }
        }
    }

    private func markAllAsRead() async {
        guard let feedManager else { return }

        switch selectedSourceFilter {
        case .feed(let feedID):
            if let feed = feeds.first(where: { $0.id == feedID }) {
                try? await feedManager.markAllAsRead(feed: feed)
            }
        case .folder(let folderID):
            let folderFeeds = feeds.filter { $0.folder?.id == folderID }
            for feed in folderFeeds {
                try? await feedManager.markAllAsRead(feed: feed)
            }
        case .all:
            try? feedManager.markAllAsReadGlobal()
        }

        reloadWithCurrentFilters()
    }

    /// Re-fetch from page 0 with the new sort order. SwiftData does the
    /// actual sorting now — see `ArticleSortOrder.sortDescriptors`. Pure
    /// in-memory sorting is wrong here because the list is paginated;
    /// reordering a 50-item slice doesn't reach the rest of the corpus.
    private func applySorting() {
        reloadWithCurrentFilters()
    }
}

/// Isolates the iOS 26 scroll-edge API so HomeView's body stays type-checkable.
/// Soft instead of hidden: with no edge effect the list ran through the
/// status bar and the iPad header capsules and its text overlapped theirs
/// (B-051). The soft style fades the content without the hard dimming that
/// B-004 turned off.
private struct SoftTopScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}
