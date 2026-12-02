import SwiftUI
import SwiftData
import UIKit

// Fix #6: Sort order for ArticleListView
// Fix #11: German translation
enum ArticleSortOrder: String, CaseIterable {
    case newest = "Neueste zuerst"
    case oldest = "Älteste zuerst"
    case title = "Nach Titel"

    var displayName: String {
        switch self {
        case .newest: return String(localized: "Neueste zuerst")
        case .oldest: return String(localized: "Älteste zuerst")
        case .title: return String(localized: "Nach Titel")
        }
    }

    var icon: String {
        switch self {
        case .newest: return "arrow.down"
        case .oldest: return "arrow.up"
        case .title: return "textformat"
        }
    }

    /// Source-of-truth `SortDescriptor` set so paginated fetches can push
    /// the user's sort choice into SwiftData instead of re-sorting only
    /// the currently-loaded slice. Crucial for HomeView, where each page
    /// is 50 items — an in-memory `.oldest` sort would yield "newest 50,
    /// of which the oldest first," which is the opposite of "globally
    /// oldest." `.title` uses `.localizedStandard` so umlauts and accents
    /// fold the same way the legacy in-memory comparator did.
    var sortDescriptors: [SortDescriptor<Article>] {
        switch self {
        case .newest:
            return [SortDescriptor(\.publishedAt, order: .reverse)]
        case .oldest:
            return [SortDescriptor(\.publishedAt, order: .forward)]
        case .title:
            return [SortDescriptor(\.title, comparator: .localizedStandard)]
        }
    }
}

struct ArticleListView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.tabBarVisibility) private var isTabBarVisible
    @Environment(\.dismiss) private var dismiss
    let feed: RSSFeed

    @Query private var articles: [Article]
    @Query private var feedLocalStates: [FeedLocalState]
    @Query(sort: \ReadingProgress.lastReadAt, order: .reverse) private var allReadingProgress: [ReadingProgress]
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @AppStorage(Constants.UserDefaultsKeys.articleListFilter) private var selectedFilterRaw: String = ArticleFilter.all.rawValue
    @AppStorage(Constants.UserDefaultsKeys.articleListDensity) private var density: ArticleListDensity = .comfortable
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var feedManager: FeedManager?
    @State private var isRefreshing = false
    @State private var showRefreshSuccess = false
    @State private var refreshError: FeedError?
    /// Cached `[articleID: scrollPosition]` so each row lookup is O(1) without
    /// rebuilding a dictionary inside every body evaluation.
    @State private var readingProgressCache: [UUID: Double] = [:]
    @AppStorage(Constants.UserDefaultsKeys.articleListSortOrder) private var sortOrderRaw: String = ArticleSortOrder.newest.rawValue
    private var selectedFilter: ArticleFilter {
        get { ArticleFilter(rawValue: selectedFilterRaw) ?? .all }
        nonmutating set { selectedFilterRaw = newValue.rawValue }
    }
    private var sortOrder: ArticleSortOrder {
        get { ArticleSortOrder(rawValue: sortOrderRaw) ?? .newest }
        nonmutating set { sortOrderRaw = newValue.rawValue }
    }
    init(feed: RSSFeed) {
        self.feed = feed

        let feedId = feed.id
        _articles = Query(
            filter: #Predicate<Article> { article in
                article.feedID == feedId
            },
            sort: [SortDescriptor(\Article.publishedAt, order: .reverse)]
        )
        _feedLocalStates = Query(
            filter: #Predicate<FeedLocalState> { $0.feedID == feedId }
        )
    }

    private var unreadCount: Int {
        feedLocalStates.first?.unreadCount ?? 0
    }

    var filteredArticles: [Article] {
        switch selectedFilter {
        case .all:
            return articles
        case .unread:
            return articles.filter { !$0.isRead }
        case .starred:
            return articles.filter { $0.isStarred }
        }
    }

    var sortedFilteredArticles: [Article] {
        ArticleListInMemoryOrdering.sorted(filteredArticles, by: sortOrder)
    }

    // MARK: - Performance Optimization: Dictionary Cache (Phase 5)

    /// Get reading progress for a specific article — O(1) lookup against the
    /// cached dictionary, rebuilt only when `allReadingProgress` changes.
    private func getReadingProgress(for article: Article) -> Double? {
        readingProgressCache[article.id]
    }

    private func rebuildReadingProgressCache() {
        readingProgressCache = Dictionary(
            uniqueKeysWithValues: allReadingProgress.map { ($0.articleID, $0.scrollPosition) }
        )
    }

    var body: some View {
        // Once per update: filtering and sorting read every article.
        let rows = sortedFilteredArticles

        ZStack {
            WaveBackground()

            List {
                // Filter dropdown
                Section {
                    HStack {
                        Menu {
                            ForEach(ArticleFilter.allCases, id: \.self) { filter in
                                Button {
                                    selectedFilter = filter
                                } label: {
                                    HStack {
                                        Text(filter.displayName)
                                        if selectedFilter == filter {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(selectedFilter.displayName)
                                    .chromeFont(fontFamily, size: 28, weight: .bold)
                                Image(systemName: "chevron.down")
                                    .font(.subheadline.weight(.medium))
                            }
                            .foregroundStyle(.primary)
                        }

                        Spacer()
                    }

                    if let refreshError {
                        RefreshErrorBanner(error: refreshError) {
                            self.refreshError = nil
                            Task { await refreshFeed() }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))

                // Article cards
                Section {
                    ForEach(rows) { article in
                        ArticleRowNavigation(article: article) {
                            ArticleCardView(
                                article: article,
                                readingProgress: getReadingProgress(for: article),
                                feedTitle: feed.title,
                                density: density,
                                dynamicTypeSize: dynamicTypeSize
                            )
                            .equatable()
                        }
                        .articleSwipeActions(article: article, feedManager: feedManager)
                        .contextMenu {
                            let aboveTargets = unreadDirectionalTargets(in: rows, around: article.id, direction: .above)
                            let belowTargets = unreadDirectionalTargets(in: rows, around: article.id, direction: .below)

                            Button {
                                if article.isRead {
                                    try? feedManager?.markAsUnread(article)
                                } else {
                                    try? feedManager?.markAsRead(article)
                                }
                            } label: {
                                Label(
                                    article.isRead ? "Mark as Unread" : "Mark as Read",
                                    systemImage: article.isRead ? "envelope.badge" : "envelope.open"
                                )
                            }

                            Button {
                                markDirectionalAsRead(aboveTargets)
                            } label: {
                                Label(String(localized: "Alle darüber als gelesen markieren"), systemImage: "arrow.up.to.line")
                            }
                            .disabled(aboveTargets.isEmpty)

                            Button {
                                markDirectionalAsRead(belowTargets)
                            } label: {
                                Label(String(localized: "Alle darunter als gelesen markieren"), systemImage: "arrow.down.to.line")
                            }
                            .disabled(belowTargets.isEmpty)

                            Button {
                                try? feedManager?.toggleStar(article)
                            } label: {
                                Label(
                                    article.isStarred
                                        ? String(localized: "Favorit entfernen")
                                        : String(localized: "Favorit hinzufügen"),
                                    systemImage: article.isStarred ? "star.slash" : "star.fill"
                                )
                            }

                            Button {
                                try? feedManager?.toggleReadLater(article)
                            } label: {
                                Label(
                                    article.isReadLater
                                        ? String(localized: "Von Später lesen entfernen")
                                        : String(localized: "Für später speichern"),
                                    systemImage: article.isReadLater ? "bookmark.slash" : "bookmark"
                                )
                            }

                            Divider()

                            ShareLink(item: article.url) {
                                Label(String(localized: "Teilen"), systemImage: "square.and.arrow.up")
                            }

                            Link(destination: article.url) {
                                Label(String(localized: "Im Browser öffnen"), systemImage: "globe")
                            }

                            Divider()

                            Button(role: .destructive) {
                                deleteArticle(article)
                            } label: {
                                Label(String(localized: "Löschen"), systemImage: "trash")
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 16))
                    }
                }

                if rows.isEmpty {
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 40))
                                .foregroundStyle(.secondary)
                            Text("Keine Artikel")
                                .chromeFont(fontFamily, size: 17, weight: .semibold)
                            Text("Zum Aktualisieren ziehen oder später erneut versuchen")
                                .chromeFont(fontFamily, size: 14)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 80)
            .refreshable {
                await refreshFeed()
            }
            .trackScrollDirection(isTabBarVisible: isTabBarVisible)
        }
        .navigationTitle(feed.title)
        .navigationBarTitleDisplayMode(.inline)
        // Note: navigationDestination for Article is defined in parent (FeedsTabView)
        .toolbar {
            ToolbarItem(id: "articlelist.menu", placement: .primaryAction) {
                Menu {
                    // Fix #6: Sort submenu
                    // Fix #11: German translation
                    ArticleListDensityMenu()
                    
                    Divider()
                    
                    Menu {
                        ForEach(ArticleSortOrder.allCases, id: \.self) { order in
                            Button {
                                sortOrder = order
                            } label: {
                                HStack {
                                    Label(order.displayName, systemImage: order.icon)
                                    if sortOrder == order {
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
                        Task {
                            await markAllAsRead()
                        }
                    } label: {
                        Label("Alle als gelesen markieren", systemImage: "envelope.open.fill")
                    }
                    .disabled(unreadCount == 0)

                    // Escape hatch: when the badge sticks at a non-zero
                    // value despite the article list being empty
                    // (orphan reference, CloudKit ghost, …), the user
                    // can wipe the counter manually. Only shown when
                    // there's actually a mismatch worth resetting.
                    if unreadCount > 0 && rows.isEmpty {
                        Divider()
                        Button(role: .destructive) {
                            feedManager?.forceResetUnreadCounter(for: feed, center: saveFailures)
                        } label: {
                            Label(
                                String(localized: "Zähler zurücksetzen (\(unreadCount))"),
                                systemImage: "arrow.counterclockwise.circle"
                            )
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.primary)
                }
            }
        }
        // Refresh success toast overlay
        .overlay(alignment: .top) {
            if showRefreshSuccess {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Aktualisiert")
                        .chromeFont(fontFamily, size: 14, weight: .medium)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .waveLiquidGlass(tier: .control, shape: Capsule())
                .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
                .transition(.move(edge: .top).combined(with: .opacity))
                .padding(.top, 8)
            }
        }
        .onAppear {
            let manager: FeedManager
            if let feedManager {
                manager = feedManager
            } else {
                manager = FeedManager(modelContext: modelContext)
                feedManager = manager
            }
            // Self-heal any drift between the feed-tab badge and the
            // articles actually visible in this list. Cheap (single
            // `fetchCount`) — runs every time the user opens the feed.
            manager.reconcileUnreadCount(for: feed)
            // PR #7: pre-build the O(1) reading-progress lookup cache so
            // row evaluations don't rebuild a dictionary inside `body`.
            rebuildReadingProgressCache()
        }
        // `allReadingProgress` is sorted by `lastReadAt` desc, so the newest
        // edit bubbles to the front. Watching `first?.lastReadAt` therefore
        // catches in-place scroll updates that wouldn't move the count
        // (Codex P2, PR #7). Belt-and-braces: also watch `.count` so
        // insertions (first read on an article) and deletions (progress
        // reset / article delete) of non-first entries still invalidate
        // the cache — neither alone covers every mutation shape.
        .onChange(of: allReadingProgress.first?.lastReadAt) { _, _ in
            rebuildReadingProgressCache()
        }
        .onChange(of: allReadingProgress.count) { _, _ in
            rebuildReadingProgressCache()
        }
    }

    private func refreshFeed() async {
        guard let feedManager else { return }
        isRefreshing = true
        refreshError = nil
        do {
            try await feedManager.refreshFeed(feed)
            ArticleOGImageResolver.shared.resetAttempts()

            // Show success indicator
            withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                showRefreshSuccess = true
            }

            // Haptic feedback
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)

            // Auto-hide toast after 2 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                    showRefreshSuccess = false
                }
            }
        } catch {
            refreshError = FeedError.classify(error)
        }
        isRefreshing = false
    }

    private func markDirectionalAsRead(_ targets: [Article]) {
        guard let feedManager, !targets.isEmpty else { return }
        _ = try? feedManager.markAsReadBatch(targets)
    }

    private func markAllAsRead() async {
        guard let feedManager else { return }
        try? await feedManager.markAllAsRead(feed: feed)
        // Pop back to the feed overview — once everything in this feed
        // is read there's nothing left to do here. No-op on iPad where
        // ArticleListView is the detail-stack root (sidebar selection
        // drives what's shown there, not push-pop).
        dismiss()
    }

    private func deleteArticle(_ article: Article) {
        // Routed through UnreadCountService so the parent feed's
        // denormalised `unreadCount` stays in sync — HomeView's
        // per-feed aggregation trusts it. Encapsulates the manual
        // decrement that previously lived here.
        try? UnreadCountService(modelContext: modelContext).deleteArticle(article)
    }
}

struct ArticleCardView: View, Equatable {
    let article: Article
    var readingProgress: Double? = nil
    var feedTitle: String? = nil
    var density: ArticleListDensity = .comfortable
    /// Passed from the list owner so `.equatable()` invalidates when system text size changes.
    var dynamicTypeSize: DynamicTypeSize = .large
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    private let cornerRadius: CGFloat = 16

    static func == (lhs: ArticleCardView, rhs: ArticleCardView) -> Bool {
        // Cheap rejection first (id + flags + small fields) so the summary
        // string comparison only runs on rows that survived everything
        // else. The previous version used `summary?.hashValue` to skip the
        // memcmp, but hash collisions are real (Swift's per-process random
        // seed doesn't change that) — a colliding pair would make SwiftUI
        // skip a row update that genuinely changed (Codex P3 round 3,
        // PR #7). Direct String `==` is unconditionally correct and
        // capped at ~320 chars per `SummaryNormalizer`, so the cost is a
        // sub-microsecond memcmp only when every cheaper field matched.
        lhs.article.id == rhs.article.id &&
        lhs.article.title == rhs.article.title &&
        lhs.article.imageURL == rhs.article.imageURL &&
        lhs.article.publishedAt == rhs.article.publishedAt &&
        lhs.article.isRead == rhs.article.isRead &&
        lhs.article.isReadLater == rhs.article.isReadLater &&
        lhs.article.isStarred == rhs.article.isStarred &&
        lhs.article.isDownloaded == rhs.article.isDownloaded &&
        lhs.article.estimatedReadingMinutes == rhs.article.estimatedReadingMinutes &&
        lhs.feedTitle == rhs.feedTitle &&
        lhs.density == rhs.density &&
        lhs.dynamicTypeSize == rhs.dynamicTypeSize &&
        lhs.readingProgressBucket == rhs.readingProgressBucket &&
        lhs.article.summary == rhs.article.summary
    }

    private var readingProgressBucket: Int? {
        guard let readingProgress else { return nil }
        return Int((readingProgress * 100).rounded())
    }

    var body: some View {
        Group {
            switch density {
            case .comfortable:
                comfortableCard
            case .compact:
                compactCard
            }
        }
        .hoverEffect(.highlight)
        // Visibility-driven OG backfill for media-less feeds (ESPN etc.).
        // Enqueue only — shared resolver caps concurrency. `generation`
        // re-arms still-visible cards after pull-to-refresh.
        .task(id: "\(article.id.uuidString)-\(ArticleOGImageResolver.shared.generation)") {
            guard article.imageURL == nil else { return }
            ArticleOGImageResolver.shared.enqueue(
                articleID: article.id,
                pageURL: article.url,
                modelContext: modelContext
            )
        }
        // Combine title/meta/summary; expose read flags that were icon-/color-only.
        .accessibilityElement(children: .combine)
        .accessibilityValue(
            ArticleCardAccessibilityValue.make(
                isRead: article.isRead,
                isStarred: article.isStarred,
                isReadLater: article.isReadLater,
                isDownloaded: article.isDownloaded,
                readingProgress: readingProgress
            )
        )
    }

    /// Comfortable markup kept 1:1 with the pre-F-007 card (plan: no visual regression).
    private var comfortableCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let imageURL = article.imageURL {
                RetryingAsyncImage(url: imageURL) { image in
                    image
                        .resizable()
                        .aspectRatio(16/9, contentMode: .fill)
                        .frame(height: 180)
                        .clipped()
                        .accessibilityHidden(true)
                        .overlay(alignment: .center) {
                            if article.isRead {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 40))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.3), radius: 4)
                            }
                        }
                } placeholder: {
                    // Plain fill: one glass layer per card makes the list hitch (B-073).
                    Rectangle()
                        .fill(Color.primary.opacity(0.04))
                        .frame(height: 180)
                        .accessibilityHidden(true)
                        .overlay {
                            if article.isRead {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.green)
                            } else {
                                Image(systemName: "photo")
                                    .font(.system(size: 32))
                                    .foregroundStyle(.secondary)
                            }
                        }
                }
            }
            // No image, no placeholder block (DES-0002): the card starts with
            // its text. Read state stays visible through the text colour.

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if let feedTitle, !feedTitle.isEmpty {
                        Text(feedTitle)
                            .chromeFont(fontFamily, size: 12, weight: .medium)
                            .foregroundStyle(DesignTokens.Colors.accent)
                            .lineLimit(1)
                        Text(verbatim: "•")
                            .font(.caption2)
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                    }
                    Text(ArticleRelativeTime.string(from: article.publishedAt, locale: locale))
                        .chromeFont(fontFamily, size: 13)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)

                    if let readingTime = article.estimatedReadingMinutes {
                        Text(verbatim: "•")
                            .font(.caption2)
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.caption2)
                                .accessibilityHidden(true)
                            Text("\(readingTime) Min.")
                                .chromeFont(fontFamily, size: 13)
                        }
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        if article.isDownloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.green)
                        }
                        if article.isReadLater {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(DesignTokens.Colors.accent)
                        }
                        if article.isStarred {
                            Image(systemName: "star.fill")
                                .foregroundStyle(.yellow)
                        }
                    }
                    .font(.caption)
                    .accessibilityHidden(true)
                }

                Text(article.title)
                    .chromeFont(fontFamily, size: 17, weight: .semibold)
                    .lineLimit(3)
                    .foregroundStyle(article.isRead ? DesignTokens.Colors.textSecondary : Color.primary)

                if let summary = SummaryNormalizer.normalize(article.summary) {
                    Text(summary)
                        .chromeFont(fontFamily, size: 15)
                        .foregroundStyle(article.isRead ? DesignTokens.Colors.textSecondary : Color.primary.opacity(0.84))
                        .lineLimit(Constants.UI.summaryLineLimit)
                }

                if let progress = readingProgress, ArticleCardAccessibilityValue.includesProgress(progress) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(Int(progress * 100))% gelesen")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(DesignTokens.Colors.accent)
                            Spacer()
                        }
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.primary.opacity(0.12))
                                    .frame(height: 4)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(DesignTokens.Colors.accent)
                                    .frame(width: geometry.size.width * progress, height: 4)
                            }
                        }
                        .frame(height: 4)
                    }
                    .padding(.top, 4)
                    .accessibilityHidden(true)
                }
            }
            .padding(14)
        }
        .background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color(.tertiarySystemBackground).opacity(article.isRead ? 0.76 : 0.88)) // lifts above the page in dark mode (DES-0005)
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(article.isRead ? 0.20 : 0.32), lineWidth: 0.7)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 4)
    }

    private var compactTitleLineLimit: Int {
        dynamicTypeSize.isAccessibilitySize ? 4 : 2
    }

    private var compactCard: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    if let feedTitle, !feedTitle.isEmpty {
                        Text(feedTitle)
                            .font(fontFamily.scaledBodyFont(size: 12, weight: .medium, relativeTo: .caption))
                            .foregroundStyle(DesignTokens.Colors.accent)
                            .lineLimit(1)
                        Text(verbatim: "•")
                            .font(.caption2)
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                    }
                    Text(ArticleRelativeTime.string(from: article.publishedAt, locale: locale))
                        .font(fontFamily.scaledBodyFont(size: 12, relativeTo: .caption))
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                        .lineLimit(1)
                    if let readingTime = article.estimatedReadingMinutes {
                        Text(verbatim: "•")
                            .font(.caption2)
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                        Text("\(readingTime) Min.")
                            .font(fontFamily.scaledBodyFont(size: 12, relativeTo: .caption))
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 5) {
                        if article.isDownloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.green)
                        }
                        if article.isReadLater {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(DesignTokens.Colors.accent)
                        }
                        if article.isStarred {
                            Image(systemName: "star.fill")
                                .foregroundStyle(.yellow)
                        }
                    }
                    .font(fontFamily.scaledBodyFont(size: 11, relativeTo: .caption2))
                    .accessibilityHidden(true)
                }

                Text(article.title)
                    .font(fontFamily.scaledBodyFont(size: 16, weight: .semibold, relativeTo: .callout))
                    .lineLimit(compactTitleLineLimit)
                    .foregroundStyle(article.isRead ? DesignTokens.Colors.textSecondary : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let progress = readingProgress, ArticleCardAccessibilityValue.includesProgress(progress) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Int(progress * 100))% gelesen")
                            .font(fontFamily.scaledBodyFont(size: 11, weight: .medium, relativeTo: .caption2))
                            .foregroundStyle(DesignTokens.Colors.accent)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.primary.opacity(0.12))
                                    .frame(height: 4)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(DesignTokens.Colors.accent)
                                    .frame(width: geometry.size.width * progress, height: 4)
                            }
                        }
                        .frame(height: 4)
                    }
                    .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let imageURL = article.imageURL {
                RetryingAsyncImage(url: imageURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 64, height: 64)
                        .clipped()
                        .accessibilityHidden(true)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 64, height: 64)
                        .overlay {
                            Image(systemName: "photo")
                                .font(.system(size: 18))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityHidden(true)
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.tertiarySystemBackground).opacity(article.isRead ? 0.76 : 0.88)) // lifts above the page in dark mode (DES-0005)
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(article.isRead ? 0.20 : 0.32), lineWidth: 0.7)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 4)
    }
}

