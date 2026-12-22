import SwiftUI
import SwiftData
import OSLog

// MARK: - Sidebar Item

enum SidebarItem: Hashable {
    case home
    case feeds
    case feed(UUID)
    case folder(UUID)
    case saved
    case search
    case settings
}

// MARK: - iPad Content View

struct iPadContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.layoutContinuity) private var layoutContinuity
    @Environment(DailyDigestPresentation.self) private var dailyDigestPresentation: DailyDigestPresentation?
    private let routeCenter = IntentRouteCenter.shared
    @AppStorage(Constants.UserDefaultsKeys.iPadColumnLayoutMode)
    private var columnLayoutMode: IPadColumnLayoutMode = .threeColumn
    @AppStorage(Constants.UserDefaultsKeys.iPadSidebarColumnWidth)
    private var sidebarColumnWidth: Double = IPadColumnWidthPreferences.sidebarIdealDefault
    @AppStorage(Constants.UserDefaultsKeys.iPadContentColumnWidth)
    private var contentColumnWidth: Double = IPadColumnWidthPreferences.contentIdealDefault
    @State private var liveSidebarWidth: Double = IPadColumnWidthPreferences.sidebarIdealDefault
    @State private var liveContentWidth: Double = IPadColumnWidthPreferences.contentIdealDefault
    @State private var selectedSidebarItem: SidebarItem? = .home
    @State private var articleSelection = IPadArticleSelectionModel()
    @State private var readingInsights = IPadReadingInsightsPresentation()
    @State private var selectedSettingsSection: SettingsSection?
    @State private var detailPath = NavigationPath()
    @State private var columns = IPadColumnPresentation()

    private var usesThreeColumnLayout: Bool {
        IPadArticleRouting.usesColumnSelection(columnLayoutMode)
    }

    /// Middle-column lists select into the detail reader in three-column mode.
    /// That includes a feed opened from Feeds: the article list is pushed on
    /// this same stack while the sidebar item stays `.feeds`.
    private var injectsArticleSelectionIntoContent: Bool {
        usesThreeColumnLayout
    }

    private var detailColumnContent: IPadDetailColumnContent {
        IPadDetailColumnPolicy.detailContent(
            sidebar: selectedSidebarItem,
            selectedArticleID: articleSelection.selectedArticleID,
            showsReadingInsights: readingInsights.isPresented
        )
    }

    /// Middle column uses selection (not stack push) whenever Settings is
    /// the sidebar item in three-column mode — even if the detail currently
    /// shows a reader because an intent selected an article (B-013).
    private var settingsListMode: SettingsListMode {
        guard usesThreeColumnLayout, selectedSidebarItem == .settings else {
            return .stackPush
        }
        return .columnSelection($selectedSettingsSection)
    }

    var body: some View {
        Group {
            if usesThreeColumnLayout {
                threeColumnSplit
            } else {
                twoColumnSplit
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            columns.splitWidth = $0
            fitSidebarOnOlderSystems()
        }
        .onChange(of: articleSelection.listPicks) { _, _ in
            guard usesThreeColumnLayout else { return }
            columns.articlePickedFromList()
            fitSidebarOnOlderSystems()
        }
        .onAppear {
            syncLiveWidthsFromStorage()
            applyLayoutContinuityIfNeeded()
            fitSidebarOnOlderSystems()
        }
        .onChange(of: sidebarColumnWidth) { _, _ in
            liveSidebarWidth = IPadColumnWidthPreferences.clampSidebar(sidebarColumnWidth)
        }
        .onChange(of: contentColumnWidth) { _, _ in
            liveContentWidth = IPadColumnWidthPreferences.clampContent(contentColumnWidth)
        }
        .onChange(of: selectedSidebarItem) { _, item in
            layoutContinuity?.noteSection(LayoutContinuityPolicy.compactTab(forSidebar: item))
            articleSelection.clear()
            readingInsights.dismiss()
            selectedSettingsSection = nil
            detailPath = NavigationPath()
        }
        .onChange(of: columnLayoutMode) { _, newMode in
            // Drop in-flight navigation state so the other layout starts clean.
            articleSelection.clear()
            readingInsights.dismiss()
            selectedSettingsSection = nil
            detailPath = NavigationPath()
            if newMode == .threeColumn {
                columns.columnVisibility = .all
                fitSidebarOnOlderSystems()
            }
        }
        .onChange(of: routeCenter.pendingArticleRoute, initial: true) { _, _ in
            attemptIPadArticleRouteClaim()
        }
        .onChange(of: dailyDigestPresentation?.dismissalCount) { _, _ in
            attemptIPadArticleRouteClaim()
        }
        .toolbar {
            ToolbarItem(placement: .keyboard) {
                Button {
                    selectedSidebarItem = .search
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            ToolbarItem(placement: .keyboard) {
                Button {
                    selectedSidebarItem = .settings
                } label: {
                    EmptyView()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            ToolbarItem(placement: .keyboard) {
                Button {
                    selectedSidebarItem = .home
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("1", modifiers: .command)
            }
            ToolbarItem(placement: .keyboard) {
                Button {
                    selectedSidebarItem = .saved
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("2", modifiers: .command)
            }
            ToolbarItem(placement: .keyboard) {
                Button {
                    selectedSidebarItem = .feeds
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("3", modifiers: .command)
            }
        }
    }

    // MARK: - Layouts

    private var threeColumnSplit: some View {
        NavigationSplitView(columnVisibility: $columns.columnVisibility) {
            iPadSidebarView(selection: $selectedSidebarItem)
                .navigationSplitViewColumnWidth(
                    min: IPadColumnWidthPreferences.sidebarMin,
                    ideal: liveSidebarWidth,
                    max: IPadColumnWidthPreferences.sidebarMax
                )
                .iPadColumnResizeHandle(
                    liveWidth: $liveSidebarWidth,
                    range: IPadColumnWidthPreferences.sidebarRange,
                    accessibilityName: "Sidebar-Breite",
                    onCommit: { sidebarColumnWidth = IPadColumnWidthPreferences.clampSidebar($0) }
                )
        } content: {
            NavigationStack {
                iPadDetailView(
                    item: selectedSidebarItem,
                    settingsListMode: settingsListMode
                )
                    .feedArticleListDestination()
                    .feedsFolderDestination()
            }
            .environment(\.iPadArticleSelection, injectsArticleSelectionIntoContent ? articleSelection : nil)
            .environment(\.iPadReadingInsights, readingInsights)
            .navigationSplitViewColumnWidth(
                min: IPadColumnWidthPreferences.contentMin,
                ideal: liveContentWidth,
                max: IPadColumnWidthPreferences.contentMax
            )
            .iPadColumnResizeHandle(
                liveWidth: $liveContentWidth,
                range: IPadColumnWidthPreferences.contentRange,
                accessibilityName: "Listen-Breite",
                onCommit: { contentColumnWidth = IPadColumnWidthPreferences.clampContent($0) }
            )
        } detail: {
            detailColumn
                .id(articleSelection.selectedArticleID)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { columns.detailWidth = $0 }
                .environment(\.iPadColumnPresentation, columns)
        }
    }

    @ViewBuilder
    private var detailColumn: some View {
        switch detailColumnContent {
        case .reader:
            iPadReaderDetailView(selection: articleSelection)
        case .readingInsights:
            NavigationStack {
                ReadingInsightsView()
            }
        case .settings:
            if let section = selectedSettingsSection {
                NavigationStack {
                    SettingsSectionDestination(section: section)
                }
                .id(section)
            } else {
                SettingsDetailPlaceholderView()
            }
        case .empty:
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WaveBackground())
        }
    }

    private var twoColumnSplit: some View {
        NavigationSplitView(columnVisibility: $columns.columnVisibility) {
            iPadSidebarView(selection: $selectedSidebarItem)
                .navigationSplitViewColumnWidth(
                    min: IPadColumnWidthPreferences.sidebarMin,
                    ideal: liveSidebarWidth,
                    max: IPadColumnWidthPreferences.sidebarMax
                )
                .iPadColumnResizeHandle(
                    liveWidth: $liveSidebarWidth,
                    range: IPadColumnWidthPreferences.sidebarRange,
                    accessibilityName: "Sidebar-Breite",
                    onCommit: { sidebarColumnWidth = IPadColumnWidthPreferences.clampSidebar($0) }
                )
        } detail: {
            NavigationStack(path: $detailPath) {
                iPadDetailView(item: selectedSidebarItem)
                    .articleReaderDestination()
                    .feedArticleListDestination()
                    .feedsFolderDestination()
            }
        }
    }

    /// See `IPadColumnPresentation.fitSidebar`. Three columns only: with two,
    /// there is no separate reader column to squeeze.
    private func fitSidebarOnOlderSystems() {
        if #available(iOS 26.0, *) { return }
        guard usesThreeColumnLayout else { return }
        columns.fitSidebar(
            containerWidth: columns.splitWidth,
            sidebarWidth: liveSidebarWidth,
            listWidth: liveContentWidth
        )
    }

    private func syncLiveWidthsFromStorage() {
        liveSidebarWidth = IPadColumnWidthPreferences.clampSidebar(sidebarColumnWidth)
        liveContentWidth = IPadColumnWidthPreferences.clampContent(contentColumnWidth)
    }

    // MARK: - Layout continuity (F-015 Slice 2)

    /// Reader-first restore after Compact→Regular remount. Scroll position
    /// returns via `ReadingProgress` when `ReaderView` loads the same article.
    private func applyLayoutContinuityIfNeeded() {
        guard let layoutContinuity else { return }
        guard let articleID = LayoutContinuityHandoff.restoredArticleID(from: layoutContinuity) else {
            // No reader to bring back: open on the section the tabs showed.
            // Not while an intent route waits: changing the sidebar clears
            // the article selection the route is about to make.
            if routeCenter.pendingArticleRoute == nil {
                selectedSidebarItem = LayoutContinuityPolicy.sidebarItem(forCompactTab: layoutContinuity.lastSection)
            }
            return
        }

        selectedSidebarItem = LayoutContinuityPolicy.preferredRegularSidebar
        // Report it even when the sidebar did not change (it mounts on Home),
        // so the next swap without a reader does not fall back to an older section.
        layoutContinuity.noteSection(LayoutContinuityPolicy.compactTab(forSidebar: LayoutContinuityPolicy.preferredRegularSidebar))
        if usesThreeColumnLayout {
            articleSelection.select(articleID)
            columns.columnVisibility = .all
        } else {
            var descriptor = FetchDescriptor<Article>(
                predicate: #Predicate { $0.id == articleID }
            )
            descriptor.fetchLimit = 1
            guard let article = try? modelContext.fetch(descriptor).first else { return }
            detailPath.append(article)
        }
    }

    // MARK: - Intent route handling (iPad)

    private func attemptIPadArticleRouteClaim() {
        guard let route = routeCenter.claimNavigation(forLayout: .regular) else { return }
        handleArticleRoute(route)
    }

    private func handleArticleRoute(_ route: ArticleRoute) {
        if let dailyDigestPresentation, dailyDigestPresentation.holdsBack(
            route,
            in: routeCenter,
            coveredArticleID: layoutContinuity?.openArticleID
        ) { return }
        guard IntentRouteCenter.shouldNavigate(route: route, visibleArticleIDs: routeCenter.visibleArticleIDs) else {
            routeCenter.finishOpenRoute(route)
            Logger.intents.info("iPadContentView: article \(route.articleID, privacy: .public) already visible — skipping navigation")
            return
        }
        let targetID = route.articleID
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        guard let article = try? modelContext.fetch(descriptor).first else {
            Logger.intents.warning("iPadContentView: article \(targetID, privacy: .public) not found — clearing route")
            routeCenter.pendingArticleRoute = nil
            return
        }

        if usesThreeColumnLayout {
            // Selection alone forces the reader detail even on Feeds/Settings.
            // Dismiss insights first so a later clear does not restore the chart.
            IPadThreeColumnArticleRoute.accept(
                articleID: targetID,
                selection: articleSelection,
                readingInsights: readingInsights
            )
            // Otherwise the columns stay as they are. Forcing `.all` slid the
            // sidebar over the content on an unfolded iPhone Duo (B-104).
            fitSidebarOnOlderSystems()
        } else {
            // Two-column: push on the detail stack (pre-F-008). Do not change
            // sidebar — that would clear detailPath via onChange.
            detailPath.append(article)
        }
        routeCenter.finishOpenRoute(route)
    }
}

// MARK: - Sidebar Folder Icon

/// Folder symbol in the folder's own colour, as in the feeds list. Only the
/// solid accent highlight replaces it with the row's contrasting foreground;
/// on the pale highlight the colour stays.
private struct SidebarFolderIcon: View {
    let color: Color
    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        Image(systemName: "folder.fill")
            .foregroundStyle(backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(color))
    }
}

// MARK: - iPad Sidebar View

struct iPadSidebarView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Binding var selection: SidebarItem?
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RSSFeed.sortOrder) private var feeds: [RSSFeed]
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query private var feedLocalStates: [FeedLocalState]
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    private var unreadCounts: [UUID: Int] {
        FeedLocalUnread.countsByFeedID(feedLocalStates)
    }

    @State private var folderDropTargetID: UUID?
    @Environment(AddFeedPresentation.self) private var addFeedPresentation: AddFeedPresentation?

    var body: some View {
        List(selection: $selection) {
            // Main navigation
            Section {
                Label("Home", systemImage: "house.fill")
                    .tag(SidebarItem.home)
                    .hoverEffect(.highlight)
                Label("Feeds", systemImage: "newspaper.fill")
                    .tag(SidebarItem.feeds)
                    .hoverEffect(.highlight)
                Label(String(localized: "Gespeichert"), systemImage: "bookmark.fill")
                    .tag(SidebarItem.saved)
                    .hoverEffect(.highlight)
                Label(String(localized: "Suche"), systemImage: "magnifyingglass")
                    .tag(SidebarItem.search)
                    .hoverEffect(.highlight)
            }

            // Folders with their feeds
            if !folders.isEmpty {
                Section(String(localized: "Ordner")) {
                    ForEach(folders) { folder in
                        DisclosureGroup {
                            ForEach(feedsInFolder(folder)) { feed in
                                feedRow(feed)
                                    .tag(SidebarItem.feed(feed.id))
                                    .hoverEffect(.highlight)
                                    .draggable(feed.id.uuidString) {
                                        feedDragPreview(feed)
                                    }
                            }
                        } label: {
                            folderLabel(folder)
                                .hoverEffect(.highlight)
                        }
                        // On the group, not its label: there the tag is
                        // ignored and a tap only expands the folder (B-101).
                        .tag(SidebarItem.folder(folder.id))
                        .dropDestination(for: String.self) { items, _ in
                            handleDropOnFolder(items: items, folder: folder)
                        } isTargeted: { isTargeted in
                            withAnimation(.easeInOut(duration: 0.2)) {
                                folderDropTargetID = isTargeted ? folder.id : nil
                            }
                        }
                    }
                }
            }

            // Unfoldered feeds — draggable into folders
            let unfolderedFeeds = feeds.filter { feed in
                !folders.contains { folder in
                    folder.feeds?.contains(where: { $0.id == feed.id }) ?? false
                }
            }
            if !unfolderedFeeds.isEmpty {
                Section {
                    ForEach(unfolderedFeeds) { feed in
                        feedRow(feed)
                            .tag(SidebarItem.feed(feed.id))
                            .hoverEffect(.highlight)
                            .draggable(feed.id.uuidString) {
                                feedDragPreview(feed)
                            }
                    }
                } header: {
                    feedsSectionHeader
                }
                .dropDestination(for: String.self) { items, _ in
                    handleDropToUnfoldered(items: items)
                }
            }

            // Empty-state when no folders and no unfoldered feeds exist.
            // CTA opens AddFeedView — same action as the Feeds-row plus (B-003).
            if folders.isEmpty && unfolderedFeeds.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Noch keine Feeds")
                            Text("Füge deinen ersten RSS-Feed hinzu")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        // Quieter than a full primary Glass CTA (device QA).
                        Button {
                            addFeedPresentation?.isPresented = true
                        } label: {
                            Label(String(localized: "Feed hinzufügen"), systemImage: "plus")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(DesignTokens.Colors.accent)
                    }
                    .padding(.vertical, 4)
                } header: {
                    feedsSectionHeader
                }
            }

            // Only folders (all feeds nested) — still expose add next to Feeds.
            if !folders.isEmpty && unfolderedFeeds.isEmpty {
                Section {
                    EmptyView()
                } header: {
                    feedsSectionHeader
                }
            }

            // Settings at bottom
            Section {
                Label(String(localized: "Einstellungen"), systemImage: "gearshape.fill")
                    .tag(SidebarItem.settings)
                    .hoverEffect(.highlight)
            }
        }
        .navigationTitle("Wave")
        .listStyle(.sidebar)
    }

    /// Feeds title + add control on one row (device QA: not next to "Wave").
    private var feedsSectionHeader: some View {
        HStack(spacing: 8) {
            Text("Feeds")
            Spacer(minLength: 0)
            Button {
                addFeedPresentation?.isPresented = true
            } label: {
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.accent)
                    .frame(minWidth: 28, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Feed hinzufügen"))
        }
        .textCase(nil)
    }

    // MARK: - Folder Label

    private func folderLabel(_ folder: Folder) -> some View {
        let isDropTarget = folderDropTargetID == folder.id
        return HStack {
            Label {
                Text(folder.name)
                    .foregroundStyle(isDropTarget ? Color.accentColor : .primary)
            } icon: {
                SidebarFolderIcon(color: isDropTarget ? .accentColor : Color(hex: folder.colorHex))
            }
            Spacer()
            let folderUnread = FeedLocalUnread.folderSum(folder, counts: unreadCounts)
            if folderUnread > 0 {
                Text(verbatim: "\(folderUnread)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Feed Row

    private func feedRow(_ feed: RSSFeed) -> some View {
        HStack(spacing: 10) {
            FeedFaviconView(feed: feed, size: 22, cornerRadius: 5)

            Text(feed.title)
                .lineLimit(1)

            Spacer()

            if (unreadCounts[feed.id] ?? 0) > 0 {
                Text(verbatim: "\(unreadCounts[feed.id] ?? 0)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Drag Preview

    private func feedDragPreview(_ feed: RSSFeed) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "newspaper")
                .font(.subheadline)
            Text(feed.title)
                .chromeFont(fontFamily, size: 14, weight: .medium)
        }
        .padding(8)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Drop Handlers

    private func handleDropOnFolder(items: [String], folder: Folder) -> Bool {
        guard let droppedID = items.first,
              let droppedUUID = UUID(uuidString: droppedID) else {
            return false
        }

        let descriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate { $0.id == droppedUUID }
        )
        guard let feed = try? modelContext.fetch(descriptor).first else {
            return false
        }

        withAnimation {
            feed.folder = folder
            modelContext.save(.userAction, "move feed to folder", center: saveFailures)
        }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return true
    }

    private func handleDropToUnfoldered(items: [String]) -> Bool {
        guard let droppedID = items.first,
              let droppedUUID = UUID(uuidString: droppedID) else {
            return false
        }

        let descriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate { $0.id == droppedUUID }
        )
        guard let feed = try? modelContext.fetch(descriptor).first else {
            return false
        }

        // Only act if feed is currently in a folder
        guard feed.folder != nil else { return false }

        withAnimation {
            feed.folder = nil
            modelContext.save(.userAction, "remove feed from folder", center: saveFailures)
        }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return true
    }

    // MARK: - Helpers

    private func feedsInFolder(_ folder: Folder) -> [RSSFeed] {
        folder.feeds?.sorted(by: { $0.sortOrder < $1.sortOrder }) ?? []
    }
}

// MARK: - iPad Content Column

/// Fills the middle split column with `WaveBackground`. Width is controlled by
/// `navigationSplitViewColumnWidth` on the content column (F-008), not a nested maxWidth clamp.
private struct IPadContentColumn: ViewModifier {
    @AppStorage(Constants.UserDefaultsKeys.iPadColumnLayoutMode)
    private var columnLayoutMode: IPadColumnLayoutMode = .threeColumn

    func body(content: Content) -> some View {
        content
            // Two-column (pre-F-008) kept a readable ~700 pt content width on
            // large iPads; three-column relies on split column widths instead.
            .frame(maxWidth: columnLayoutMode == .twoColumn ? 700 : .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(WaveBackground())
    }
}

private extension View {
    func iPadDetailColumn() -> some View { modifier(IPadContentColumn()) }
}

// MARK: - Detail column policy (testable)

/// What the three-column detail pane should show. One decision so reader
/// selection always beats Settings (B-013) without a second boolean in the view.
enum IPadDetailColumnContent: Equatable {
    case reader
    case readingInsights
    case settings
    case empty
}

/// Pure rules for the iPad detail column.
enum IPadDetailColumnPolicy {
    /// Sidebar contexts that host article lists (middle column gets selection).
    static func showsArticleListContext(_ sidebar: SidebarItem?) -> Bool {
        switch sidebar {
        case .feeds, .settings:
            return false
        case .home, .feed, .folder, .saved, .search, .none:
            return true
        }
    }

    static func detailContent(
        sidebar: SidebarItem?,
        selectedArticleID: UUID?,
        showsReadingInsights: Bool = false
    ) -> IPadDetailColumnContent {
        if selectedArticleID != nil { return .reader }
        if showsReadingInsights && showsArticleListContext(sidebar) { return .readingInsights }
        if sidebar == .settings { return .settings }
        if showsArticleListContext(sidebar) { return .reader }
        return .empty
    }
}

// MARK: - iPad Reader Detail

struct iPadReaderDetailView: View {
    var selection: IPadArticleSelectionModel

    var body: some View {
        Group {
            if let selectedArticleID = selection.selectedArticleID {
                iPadSelectedArticleDetail(articleID: selectedArticleID, selection: selection)
                    .id(selectedArticleID)
            } else {
                iPadReaderPlaceholderView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WaveBackground())
    }
}

/// Observes the selected article via `@Query` so a delete invalidates the
/// view and clears stale selection (F-008 plan).
private struct iPadSelectedArticleDetail: View {
    let articleID: UUID
    var selection: IPadArticleSelectionModel
    @Query private var articles: [Article]

    init(articleID: UUID, selection: IPadArticleSelectionModel) {
        self.articleID = articleID
        self.selection = selection
        let matchedID = articleID
        _articles = Query(filter: #Predicate<Article> { $0.id == matchedID })
    }

    var body: some View {
        Group {
            if let article = articles.first {
                ReaderView(article: article)
                    .id(article.id)
                    // Three-column detail: list stays visible — hide back chrome (F-011).
                    .environment(
                        \.readerShowsBackButton,
                        ReaderBackChrome.showsBackButton(isIPadThreeColumnDetail: true)
                    )
            } else {
                iPadReaderPlaceholderView()
                    .task {
                        // Local store: empty Query means the row is gone.
                        // Only clear when this detail still owns the ID (avoids
                        // racing a newer select). Device QA: confirm no
                        // Placeholder→Clear flash on a fresh select.
                        if selection.selectedArticleID == articleID {
                            selection.clear()
                        }
                    }
            }
        }
    }
}

struct iPadReaderPlaceholderView: View {
    var body: some View {
        EmptyStateView(
            icon: "doc.text",
            title: String(localized: "Artikel auswählen"),
            subtitle: String(localized: "Wähle einen Artikel aus der Liste, um ihn hier zu lesen.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - iPad Detail View

struct iPadDetailView: View {
    let item: SidebarItem?
    var settingsListMode: SettingsListMode = .stackPush
    @Query private var feeds: [RSSFeed]
    @Query private var folders: [Folder]
    @State private var scrollToTopTrigger = UUID()

    var body: some View {
        Group {
            switch item {
            case .home, .none:
                HomeView(scrollToTopTrigger: scrollToTopTrigger)
                    .iPadDetailColumn()
            case .feeds:
                FeedsTabView()
                    .iPadDetailColumn()
            case .feed(let feedID):
                if let feed = feeds.first(where: { $0.id == feedID }) {
                    ArticleListView(feed: feed)
                        .iPadDetailColumn()
                } else {
                    ContentUnavailableView(
                        String(localized: "Feed nicht gefunden"),
                        systemImage: "newspaper"
                    )
                }
            case .folder(let folderID):
                if let folder = folders.first(where: { $0.id == folderID }) {
                    FolderArticlesView(folder: folder)
                        .iPadDetailColumn()
                } else {
                    ContentUnavailableView(
                        String(localized: "Ordner nicht gefunden"),
                        systemImage: "folder"
                    )
                }
            case .saved:
                SavedView(scrollToTopTrigger: scrollToTopTrigger)
                    .iPadDetailColumn()
            case .search:
                SearchView()
                    .iPadDetailColumn()
            case .settings:
                SettingsView(listMode: settingsListMode)
            }
        }
    }
}
