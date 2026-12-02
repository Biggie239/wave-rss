import SwiftUI
import SwiftData

enum SavedFilter: String, CaseIterable {
    case favourites = "Favoriten"
    case readLater = "Später Lesen"
    case downloaded = "Downloads"

    var displayName: String {
        switch self {
        case .favourites: return String(localized: "Favoriten")
        case .readLater: return String(localized: "Später lesen")
        case .downloaded: return String(localized: "Downloads")
        }
    }
}

// Fix #10: Sort order for Saved View
enum SortOrder: String, CaseIterable {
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
}

struct SavedView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    var scrollToTopTrigger: UUID = UUID()
    @Environment(\.tabBarVisibility) private var isTabBarVisible
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RSSFeed.sortOrder) private var feeds: [RSSFeed]

    @Query(filter: #Predicate<Article> { $0.isReadLater == true }, sort: \Article.createdAt, order: .reverse)
    private var readLaterArticles: [Article]

    @Query(filter: #Predicate<Article> { $0.isStarred == true }, sort: \Article.publishedAt, order: .reverse)
    private var starredArticles: [Article]

    @Query(filter: #Predicate<Article> { $0.isDownloaded == true }, sort: \Article.downloadedAt, order: .reverse)
    private var downloadedArticles: [Article]

    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @AppStorage(Constants.UserDefaultsKeys.articleListDensity) private var density: ArticleListDensity = .comfortable
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(Constants.UserDefaultsKeys.savedFilter) private var selectedFilterRaw: String = SavedFilter.favourites.rawValue
    @State private var feedManager: FeedManager?
    @AppStorage(Constants.UserDefaultsKeys.savedSortOrder) private var sortOrderRaw: String = SortOrder.newest.rawValue
    private var selectedFilter: SavedFilter {
        get { SavedFilter(rawValue: selectedFilterRaw) ?? .favourites }
        nonmutating set { selectedFilterRaw = newValue.rawValue }
    }
    private var selectedFilterBinding: Binding<SavedFilter> {
        Binding(
            get: { SavedFilter(rawValue: selectedFilterRaw) ?? .favourites },
            set: { selectedFilterRaw = $0.rawValue }
        )
    }
    private var sortOrder: SortOrder {
        get { SortOrder(rawValue: sortOrderRaw) ?? .newest }
        nonmutating set { sortOrderRaw = newValue.rawValue }
    }
    private var feedByID: [UUID: RSSFeed] {
        Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0) })
    }

    private var filteredArticles: [Article] {
        let articles: [Article]
        switch selectedFilter {
        case .readLater: articles = readLaterArticles
        case .favourites: articles = starredArticles
        case .downloaded: articles = downloadedArticles
        }

        // Fix #10: Apply sort order
        switch sortOrder {
        case .newest:
            return articles.sorted { $0.publishedAt > $1.publishedAt }
        case .oldest:
            return articles.sorted { $0.publishedAt < $1.publishedAt }
        case .title:
            return articles.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    var body: some View {
        // Once per update: sorting reads every article.
        let rows = filteredArticles

        ZStack {
            WaveBackground()

            VStack(spacing: 0) {
                segmentedFilter

                if rows.isEmpty {
                    emptyState
                    Spacer()
                } else {
                    articleList(rows)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .navigationTitle("Gespeichert")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(id: "saved.menu", placement: .primaryAction) {
                Menu {
                    ArticleListDensityMenu()

                    Divider()

                    // Fix #10: Sort submenu
                    Menu {
                        ForEach(SortOrder.allCases, id: \.self) { order in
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
                    
                    // Delete options for all tabs
                    if selectedFilter == .readLater && !readLaterArticles.isEmpty {
                        Button(role: .destructive) {
                            clearAllReadLater()
                        } label: {
                            Label("Alle entfernen", systemImage: "trash")
                        }
                    }
                    if selectedFilter == .favourites && !starredArticles.isEmpty {
                        Button(role: .destructive) {
                            clearAllFavourites()
                        } label: {
                            Label("Alle Favoriten entfernen", systemImage: "star.slash")
                        }
                    }
                    // Fix #10: Delete option for Downloads tab
                    if selectedFilter == .downloaded && !downloadedArticles.isEmpty {
                        Button(role: .destructive) {
                            clearAllDownloads()
                        } label: {
                            Label("Alle Downloads entfernen", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            if feedManager == nil {
                feedManager = FeedManager(modelContext: modelContext)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: selectedFilter == .readLater ? "bookmark" :
                  selectedFilter == .favourites ? "star" : "arrow.down.circle")
                .font(.system(size: 48))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.secondary)
            Text(selectedFilter == .readLater ? "Keine Artikel gespeichert" :
                 selectedFilter == .favourites ? "Keine Favoriten" : "Keine Downloads")
                .chromeFont(fontFamily, size: 20, weight: .semibold)
            Text(selectedFilter == .readLater ? "Artikel werden automatisch entfernt, wenn sie gelesen werden" :
                 selectedFilter == .favourites ? "Markiere Artikel mit einem Stern" :
                 "Lade Artikel für die Offline-Nutzung herunter")
                .chromeFont(fontFamily, size: 14)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .padding(.top, DesignTokens.Spacing.xl)
        .animation(DesignTokens.LiquidGlass.controlStateAnimation, value: selectedFilter)
    }

    private var segmentedFilter: some View {
        Picker("Filter", selection: selectedFilterBinding) {
            ForEach(SavedFilter.allCases, id: \.self) { filter in
                Text(filter.displayName).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .padding(.top, DesignTokens.Spacing.sm)
        .padding(.bottom, DesignTokens.Spacing.md)
        .padding(.horizontal, DesignTokens.Spacing.lg)
    }

    private func articleList(_ rows: [Article]) -> some View {
        let feedByID = feedByID

        return ScrollView {
            ScrollViewReader { proxy in
            VStack(spacing: 0) {
                Color.clear.frame(height: 0).id("savedTop")

                LazyVStack(spacing: 16) {
                    ForEach(rows) { article in
                        ArticleRowNavigation(article: article) {
                            ArticleCardView(
                                article: article,
                                feedTitle: article.feedID.flatMap { feedByID[$0]?.title },
                                density: density,
                                dynamicTypeSize: dynamicTypeSize
                            )
                            .equatable()
                        }
                        .contextMenu {
                            contextMenuItems(for: article, in: rows)
                        }
                        .articleSwipeActions(article: article, feedManager: feedManager)
                    }
                }
                .padding(16)
                .padding(.bottom, 80)
            }
            .onChange(of: scrollToTopTrigger) { _, _ in
                withAnimation {
                    proxy.scrollTo("savedTop", anchor: .top)
                }
            }
            } // ScrollViewReader
        }
        .trackScrollDirection(isTabBarVisible: isTabBarVisible)
    }

    @ViewBuilder
    private func contextMenuItems(for article: Article, in rows: [Article]) -> some View {
        let aboveTargets = unreadDirectionalTargets(in: rows, around: article.id, direction: .above)
        let belowTargets = unreadDirectionalTargets(in: rows, around: article.id, direction: .below)

        if selectedFilter == .readLater {
            Button {
                try? feedManager?.toggleReadLater(article)
            } label: {
                Label("Entfernen", systemImage: "bookmark.slash")
            }
        }

        if selectedFilter == .favourites {
            Button {
                try? feedManager?.toggleStar(article)
            } label: {
                Label("Favorit entfernen", systemImage: "star.slash")
            }
        }

        if selectedFilter != .favourites {
            Button {
                try? feedManager?.toggleStar(article)
            } label: {
                Label(article.isStarred ? "Favorit entfernen" : "Favorit", systemImage: article.isStarred ? "star.slash" : "star.fill")
            }
        }

        if selectedFilter != .readLater {
            Button {
                try? feedManager?.toggleReadLater(article)
            } label: {
                Label(article.isReadLater ? "Aus Später lesen entfernen" : "Später lesen", systemImage: article.isReadLater ? "bookmark.slash" : "bookmark")
            }
        }

        Button {
            markDirectionalAsRead(aboveTargets)
        } label: {
            Label("Mark all above as read", systemImage: "arrow.up.to.line")
        }
        .disabled(aboveTargets.isEmpty)

        Button {
            markDirectionalAsRead(belowTargets)
        } label: {
            Label("Mark all below as read", systemImage: "arrow.down.to.line")
        }
        .disabled(belowTargets.isEmpty)

        Button(role: .destructive) {
            // Routed through UnreadCountService so the parent feed's
            // denormalised `unreadCount` stays in sync — HomeView's
            // per-feed aggregation trusts it.
            try? UnreadCountService(modelContext: modelContext).deleteArticle(article)
        } label: {
            Label("Löschen", systemImage: "trash")
        }
    }


    private func clearAllReadLater() {
        for article in readLaterArticles {
            try? feedManager?.toggleReadLater(article)
        }
    }

    private func markDirectionalAsRead(_ targets: [Article]) {
        guard let feedManager, !targets.isEmpty else { return }
        _ = try? feedManager.markAsReadBatch(targets)
    }

    private func clearAllFavourites() {
        for article in starredArticles {
            try? feedManager?.toggleStar(article)
        }
    }
    
    // Fix #10: Clear all downloads function
    private func clearAllDownloads() {
        for article in downloadedArticles {
            article.isDownloaded = false
            article.downloadedAt = nil
        }
        modelContext.save(.userAction, "clear downloads", center: saveFailures)
    }
}
