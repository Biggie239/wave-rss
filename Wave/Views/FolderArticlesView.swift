import SwiftUI
import SwiftData

/// Landing screen for a folder: feed index with „Alle“, then per-feed rows.
/// Article lists open one level deeper (all-folder or single feed).
struct FolderArticlesView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.tabBarVisibility) private var isTabBarVisible
    let folder: Folder

    @Query(sort: \RSSFeed.sortOrder) private var allFeeds: [RSSFeed]
    @Query private var feedLocalStates: [FeedLocalState]
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @State private var feedManager: FeedManager?
    @State private var editMode: EditMode = .inactive
    @State private var feedToDelete: RSSFeed?
    @State private var showDeleteConfirmation = false
    @State private var persistenceErrorMessage: String?

    /// Feeds in this folder — always from the live `@Query`, not the relationship cache.
    private var folderFeeds: [RSSFeed] {
        allFeeds
            .filter { $0.folder?.id == folder.id }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var folderUnreadCount: Int {
        let counts = FeedLocalUnread.countsByFeedID(feedLocalStates)
        return folderFeeds.reduce(0) { $0 + (counts[$1.id] ?? 0) }
    }

    init(folder: Folder) {
        self.folder = folder
    }

    var body: some View {
        ZStack {
            WaveBackground()

            if folderFeeds.isEmpty {
                emptyState
            } else {
                feedIndexList
            }
        }
        .navigationTitle(folder.name)
        .environment(\.editMode, $editMode)
        .toolbar {
            if !folderFeeds.isEmpty {
                ToolbarItem(id: "folderfeeds.edit", placement: .primaryAction) {
                    Button(editMode.isEditing ? String(localized: "Fertig") : String(localized: "Bearbeiten")) {
                        withAnimation(DesignTokens.Animation.spring) {
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                    }
                }
            }
        }
        .feedDeleteConfirmation(
            isPresented: $showDeleteConfirmation,
            feed: feedToDelete
        ) { feed in
            withAnimation(DesignTokens.Animation.spring) {
                _ = FeedDeletion.delete(feed, in: modelContext, center: saveFailures)
            }
            feedToDelete = nil
        }
        .alert(String(localized: "Fehler"), item: $persistenceErrorMessage) { _ in
            Button("OK", role: .cancel) { }
        } message: { message in
            Text(message)
        }
        .onAppear {
            if feedManager == nil {
                feedManager = FeedManager(modelContext: modelContext)
            }
        }
        .onChange(of: folderFeeds.isEmpty) { _, isEmpty in
            if isEmpty, editMode.isEditing {
                editMode = .inactive
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.system(size: 40))
                .foregroundStyle(DesignTokens.Colors.textSecondary)
            Text("Keine Feeds")
                .chromeFont(fontFamily, size: 17, weight: .semibold)
            Text("Verschiebe Feeds in diesen Ordner, um sie hier zu sehen.")
                .chromeFont(fontFamily, size: 14)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var feedIndexList: some View {
        List {
            // Hide „Alle“ while editing so delete/reorder chrome owns the list (F-012).
            if !editMode.isEditing {
                Section {
                    NavigationLink(value: FeedsFolderRoute.allArticles(folder.id)) {
                        FolderFeedIndexRow(
                            title: String(localized: "Alle"),
                            systemImage: "square.stack.3d.up.fill",
                            unreadCount: folderUnreadCount,
                            fontFamily: fontFamily,
                            tint: Color(hex: folder.colorHex)
                        )
                    }
                    .listRowBackground(Color.clear)
                    .contentShape(Rectangle())
                    .accessibilityHint(String(localized: "Alle Artikel aus diesem Ordner anzeigen"))
                }
            }

            Section {
                ForEach(folderFeeds) { feed in
                    folderFeedRow(feed)
                        .listRowBackground(Color.clear)
                        .contentShape(Rectangle())
                        .modifier(FolderFeedRowActions(
                            isEditing: editMode.isEditing,
                            onRemoveFromFolder: { removeFromFolder(feed) },
                            onDelete: { requestDelete(feed) }
                        ))
                }
                .onMove(perform: moveFeeds)
                .onDelete { indexSet in
                    for index in indexSet.sorted().reversed() where folderFeeds.indices.contains(index) {
                        requestDelete(folderFeeds[index])
                        break
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 80)
        .refreshable {
            guard let feedManager else { return }
            _ = await feedManager.refreshAllFeedsWithResult(feeds: Array(folderFeeds))
            ArticleOGImageResolver.shared.resetAttempts()
        }
        .trackScrollDirection(isTabBarVisible: isTabBarVisible)
    }

    @ViewBuilder
    private func folderFeedRow(_ feed: RSSFeed) -> some View {
        let row = FolderFeedIndexRow(
            title: feed.title,
            systemImage: nil,
            feed: feed,
            unreadCount: FeedLocalUnread.countsByFeedID(feedLocalStates)[feed.id] ?? 0,
            fontFamily: fontFamily
        )
        // Plain rows in edit mode so red-minus / reorder handles receive taps
        // instead of the NavigationLink (F-012).
        if editMode.isEditing {
            row
        } else {
            // Same `RSSFeed` value path as unfoldered feeds (B-019) — avoids the
            // folder-route ID→model `@Query` hop before `ArticleListView`.
            NavigationLink(value: feed) {
                row
            }
        }
    }

    private func requestDelete(_ feed: RSSFeed) {
        feedToDelete = feed
        showDeleteConfirmation = true
    }

    /// Clears folder membership only — subscription and articles stay (F-014).
    private func removeFromFolder(_ feed: RSSFeed) {
        do {
            try FolderService(modelContext: modelContext)
                .assignFeedToFolder(feed, folder: nil)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            modelContext.rollback()
            persistenceErrorMessage = String(localized: "Entfernen fehlgeschlagen. Bitte erneut versuchen.")
        }
    }

    private func moveFeeds(from source: IndexSet, to destination: Int) {
        do {
            try FolderService(modelContext: modelContext)
                .reorderFeeds(from: source, to: destination, within: folderFeeds)
        } catch {
            modelContext.rollback()
            persistenceErrorMessage = String(localized: "Sortieren fehlgeschlagen. Bitte erneut versuchen.")
        }
    }
}

/// Browse-mode swipe/context for folder feeds. Hidden while editing so
/// Bearbeiten owns the row (F-012/F-014). Leading remove requires a deliberate
/// partial swipe — no full-swipe — to avoid accidental membership clears.
private struct FolderFeedRowActions: ViewModifier {
    let isEditing: Bool
    let onRemoveFromFolder: () -> Void
    let onDelete: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEditing {
            content
        } else {
            content
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button(action: onRemoveFromFolder) {
                        Label("Aus Ordner entfernen", systemImage: "folder.badge.minus")
                    }
                    .tint(DesignTokens.Colors.accent)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive, action: onDelete) {
                        Label("Löschen", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button(action: onRemoveFromFolder) {
                        Label("Aus Ordner entfernen", systemImage: "folder.badge.minus")
                    }
                    Button(role: .destructive, action: onDelete) {
                        Label("Feed löschen", systemImage: "trash")
                    }
                }
        }
    }
}

// MARK: - Index row

private struct FolderFeedIndexRow: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    let title: String
    var systemImage: String? = nil
    var feed: RSSFeed? = nil
    let unreadCount: Int
    let fontFamily: ReaderFontFamily
    var tint: Color = DesignTokens.Colors.accent

    var body: some View {
        HStack(spacing: 12) {
            if let feed {
                FeedFaviconView(feed: feed, size: 28, cornerRadius: 7)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: 7))
            }

            Text(title)
                .chromeFont(fontFamily, size: 16, weight: .medium)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            if unreadCount > 0 {
                Text(verbatim: "\(unreadCount)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.onAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(waveAccentFill)
                    .clipShape(Capsule())
                    .accessibilityLabel("\(unreadCount) \(String(localized: "ungelesen"))")
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - All articles in folder

struct FolderAllArticlesView: View {
    let folder: Folder

    @Query(sort: \RSSFeed.sortOrder) private var feeds: [RSSFeed]
    @Query private var feedLocalStates: [FeedLocalState]
    @AppStorage(Constants.UserDefaultsKeys.articleListSortOrder) private var sortOrderRaw: String = ArticleSortOrder.newest.rawValue
    @State private var feedManager: FeedManager?
    @Environment(\.modelContext) private var modelContext

    private var sortOrder: ArticleSortOrder {
        get { ArticleSortOrder(rawValue: sortOrderRaw) ?? .newest }
        nonmutating set { sortOrderRaw = newValue.rawValue }
    }

    private var folderFeeds: [RSSFeed] {
        feeds.filter { $0.folder?.id == folder.id }.sorted { $0.sortOrder < $1.sortOrder }
    }

    private func unreadCount(of folderFeeds: [RSSFeed]) -> Int {
        let counts = FeedLocalUnread.countsByFeedID(feedLocalStates)
        return folderFeeds.reduce(0) { $0 + (counts[$1.id] ?? 0) }
    }

    var body: some View {
        let folderFeeds = folderFeeds

        ZStack {
            WaveBackground()

            FolderArticleList(
                feedTitles: Dictionary(uniqueKeysWithValues: folderFeeds.map { ($0.id, $0.title) }),
                sortOrder: sortOrder,
                feedManager: feedManager
            ) {
                guard let feedManager else { return }
                _ = await feedManager.refreshAllFeedsWithResult(feeds: folderFeeds)
                ArticleOGImageResolver.shared.resetAttempts()
            }
        }
        .navigationTitle(String(localized: "Alle"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(id: "folderarticles.menu", placement: .primaryAction) {
                Menu {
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
                            await markAllAsRead(in: folderFeeds)
                        }
                    } label: {
                        Label("Alle als gelesen markieren", systemImage: "envelope.open.fill")
                    }
                    .disabled(unreadCount(of: folderFeeds) == 0)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(String(localized: "Weitere Optionen"))
                .accessibilityHint(String(localized: "Darstellung wählen"))
            }
        }
        .onAppear {
            if feedManager == nil {
                feedManager = FeedManager(modelContext: modelContext)
            }
        }
    }

    private func markAllAsRead(in folderFeeds: [RSSFeed]) async {
        guard let feedManager else { return }
        // Same multi-feed path as Home folder filter — keeps local unread badges honest.
        for feed in folderFeeds {
            try? await feedManager.markAllAsRead(feed: feed)
        }
    }
}

/// The folder's articles. A view of its own because `@Query` needs the feed
/// IDs up front: the store then delivers this folder only, without article
/// bodies, instead of every article in the app (B-060).
private struct FolderArticleList: View {
    @Environment(\.tabBarVisibility) private var isTabBarVisible
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @AppStorage(Constants.UserDefaultsKeys.articleListDensity) private var density: ArticleListDensity = .comfortable
    @Query private var articles: [Article]

    let feedTitles: [UUID: String]
    let sortOrder: ArticleSortOrder
    let feedManager: FeedManager?
    let refresh: () async -> Void

    init(
        feedTitles: [UUID: String],
        sortOrder: ArticleSortOrder,
        feedManager: FeedManager?,
        refresh: @escaping () async -> Void
    ) {
        self.feedTitles = feedTitles
        self.sortOrder = sortOrder
        self.feedManager = feedManager
        self.refresh = refresh

        _articles = Query(.folderList(feedIDs: feedTitles.keys))
    }

    var body: some View {
        // Same in-memory sort as `ArticleListView` — query is newest-first (F-013).
        let rows = ArticleListInMemoryOrdering.sorted(articles, by: sortOrder)

        List {
            Section {
                ForEach(rows) { article in
                    ArticleRowNavigation(article: article) {
                        ArticleCardView(
                            article: article,
                            feedTitle: article.feedID.flatMap { feedTitles[$0] },
                            density: density,
                            dynamicTypeSize: dynamicTypeSize
                        )
                        .equatable()
                    }
                    .articleSwipeActions(article: article, feedManager: feedManager)
                    .contextMenu {
                        articleContextMenu(article)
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
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                        Text("Keine Artikel")
                            .chromeFont(fontFamily, size: 17, weight: .semibold)
                        Text("Artikel aus Feeds in diesem Ordner erscheinen hier")
                            .chromeFont(fontFamily, size: 14)
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                            .multilineTextAlignment(.center)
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
            await refresh()
        }
        .trackScrollDirection(isTabBarVisible: isTabBarVisible)
    }

    @ViewBuilder
    private func articleContextMenu(_ article: Article) -> some View {
        Button {
            if article.isRead {
                try? feedManager?.markAsUnread(article)
            } else {
                try? feedManager?.markAsRead(article)
            }
        } label: {
            Label(
                article.isRead ? "Als ungelesen markieren" : "Als gelesen markieren",
                systemImage: article.isRead ? "envelope.badge" : "envelope.open"
            )
        }

        Button {
            try? feedManager?.toggleStar(article)
        } label: {
            Label(
                article.isStarred ? "Favorit entfernen" : "Favorit",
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
}
