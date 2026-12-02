import SwiftUI
import SwiftData

struct FeedsTabView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Environment(\.waveAccentFill) private var waveAccentFill
    @Environment(\.modelContext) private var modelContext
    @Environment(\.tabBarVisibility) private var isTabBarVisible
    @Query(sort: \RSSFeed.sortOrder) private var feeds: [RSSFeed]
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query private var feedLocalStates: [FeedLocalState]

    @Environment(AddFeedPresentation.self) private var addFeedPresentation: AddFeedPresentation?
    @State private var folderDropTargetID: UUID?
    @State private var feedManager: FeedManager?
    @State private var isRefreshing = false
    @State private var showRefreshToast = false
    @State private var refreshToastMessage = ""
    @State private var refreshToastIsError = false
    @State private var recommendedFeeds: [RecommendedFeed] = []
    @State private var feedToDelete: RSSFeed?
    @State private var showDeleteConfirmation = false
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @AppStorage(Constants.UserDefaultsKeys.feedListSortAlphabetically) private var sortAlphabetically = false

    private var unreadCounts: [UUID: Int] {
        FeedLocalUnread.countsByFeedID(feedLocalStates)
    }

    private var feedsWithoutFolder: [RSSFeed] {
        let unfoldered = feeds.filter { $0.folder == nil }
        if sortAlphabetically {
            return unfoldered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return unfoldered
    }

    var body: some View {
        ZStack {
            WaveBackground()

            if feeds.isEmpty {
                emptyStateView
            } else {
                feedList
            }
        }
        .navigationTitle("Feeds")
        .toolbar {
            ToolbarItem(id: "feeds.add", placement: .primaryAction) {
                Button {
                    addFeedPresentation?.isPresented = true
                } label: {
                    Image(systemName: "plus")
                }
            }

            ToolbarItem(id: "feeds.refresh", placement: .secondaryAction) {
                Button {
                    Task { await refreshAllFeeds() }
                } label: {
                    Label("Aktualisieren", systemImage: "arrow.clockwise")
                }
                .disabled(feeds.isEmpty || isRefreshing)
            }

            ToolbarItem(id: "feeds.markAllRead", placement: .secondaryAction) {
                Button {
                    try? feedManager?.markAllAsReadGlobal()
                } label: {
                    Label("Alle als gelesen markieren", systemImage: "envelope.open.fill")
                }
                .disabled(feeds.allSatisfy { (unreadCounts[$0.id] ?? 0) == 0 })
            }

            ToolbarItem(id: "feeds.sortAZ", placement: .secondaryAction) {
                Button {
                    sortAlphabetically.toggle()
                } label: {
                    Label(
                        sortAlphabetically ? String(localized: "Eigene Reihenfolge") : String(localized: "Alphabetisch sortieren"),
                        systemImage: sortAlphabetically ? "arrow.up.arrow.down" : "textformat.abc"
                    )
                }
            }

            ToolbarItem(id: "feeds.manageFolders", placement: .secondaryAction) {
                NavigationLink(value: "manageFolders") {
                    HStack {
                        Image(systemName: "folder")
                        Text("Ordner verwalten")
                    }
                }
            }

            ToolbarItem(id: "feeds.manageFeeds", placement: .secondaryAction) {
                NavigationLink(value: "manageFeeds") {
                    HStack {
                        Image(systemName: "slider.horizontal.3")
                        Text("Feeds verwalten")
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            if showRefreshToast {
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
        .navigationDestination(for: String.self) { destination in
            switch destination {
            case "manageFolders":
                FolderManagementView()
            case "manageFeeds":
                ManageFeedsView()
            default:
                EmptyView()
            }
        }
        .feedDeleteConfirmation(
            isPresented: $showDeleteConfirmation,
            feed: feedToDelete
        ) { feed in
            withAnimation {
                _ = FeedDeletion.delete(feed, in: modelContext, center: saveFailures)
            }
            feedToDelete = nil
        }
        .onAppear {
            showTabBarIfNeeded()
            if feedManager == nil {
                feedManager = FeedManager(modelContext: modelContext)
                // Prune read articles older than 30 days on each app session
                try? feedManager?.pruneOldArticles()
            }
            loadRecommendations()
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        // Large text scrolls instead of truncating the hint and the button.
        ViewThatFits(in: .vertical) {
            emptyStateContent
            ScrollView { emptyStateContent }
        }
    }

    private var emptyStateContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "newspaper")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Noch keine Feeds")
                .chromeFont(fontFamily, size: 20, weight: .semibold)
            Text("Füge deinen ersten RSS-Feed hinzu, um zu beginnen")
                .chromeFont(fontFamily, size: 15)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            GlassButton(String(localized: "Feed hinzufügen"), icon: "plus.circle.fill", style: .primary) {
                addFeedPresentation?.isPresented = true
            }
            .padding(.top, 8)
        }
        .padding()
    }

    // MARK: - Feed List with Drag & Drop

    private var feedList: some View {
        List {
            // Discover recommendations
            if !recommendedFeeds.isEmpty {
                Section {
                    DiscoverSectionView(
                        recommendations: recommendedFeeds,
                        onSubscribe: subscribeToRecommendedFeed
                    )
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }

            // Folders section — drop feeds onto folders
            if !folders.isEmpty {
                Section {
                    ForEach(folders) { folder in
                        NavigationLink(value: FeedsFolderRoute.folder(folder.id)) {
                            folderRow(folder)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .contentShape(Rectangle())
                        .dropDestination(for: String.self) { items, _ in
                            handleDropOnFolder(items: items, folder: folder)
                        } isTargeted: { isTargeted in
                            withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                                folderDropTargetID = isTargeted ? folder.id : nil
                            }
                        }
                    }
                    .onMove(perform: moveFolders)
                } header: {
                    Text("Ordner")
                        .chromeFont(fontFamily, size: 13, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
            }

            // Feeds without folder — draggable + reorderable
            Section {
                ForEach(feedsWithoutFolder) { feed in
                    NavigationLink(value: feed) {
                        feedRow(feed)
                    }
                    .listRowBackground(Color.clear)
                    .draggable(feed.id.uuidString) {
                        feedDragPreview(feed)
                    }
                    .dropDestination(for: String.self) { items, _ in
                        handleDropOnFeed(items: items, targetFeed: feed)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            feedToDelete = feed
                            showDeleteConfirmation = true
                        } label: {
                            Label("Löschen", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        if !folders.isEmpty {
                            Menu {
                                ForEach(folders) { folder in
                                    Button {
                                        withAnimation {
                                            feed.folder = folder
                                            modelContext.save(.userAction, "move feed to folder", center: saveFailures)
                                        }
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    } label: {
                                        Label(folder.name, systemImage: "folder.fill")
                                    }
                                }
                            } label: {
                                Label("In Ordner verschieben", systemImage: "folder.badge.plus")
                            }
                        }

                        Divider()

                        Button(role: .destructive) {
                            feedToDelete = feed
                            showDeleteConfirmation = true
                        } label: {
                            Label("Feed löschen", systemImage: "trash")
                        }
                    }
                }

                // Spacer to prevent last item from being hidden under tab bar
                Color.clear
                    .frame(height: 60)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } header: {
                if !folders.isEmpty {
                    Text("Feeds")
                        .chromeFont(fontFamily, size: 13, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await refreshAllFeeds() }
        .trackScrollDirection(isTabBarVisible: isTabBarVisible)
    }

    // MARK: - Drag Preview

    private func feedDragPreview(_ feed: RSSFeed) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "newspaper")
                .font(.subheadline)
            Text(feed.title)
                .chromeFont(fontFamily, size: 14, weight: .medium)
                .lineLimit(1)
        }
        .padding(8)
        .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Row Views

    private func feedRow(_ feed: RSSFeed) -> some View {
        HStack(spacing: 12) {
            FeedFaviconView(feed: feed, size: 28, cornerRadius: 6)

            Text(feed.title)
                .chromeFont(fontFamily, size: 15)
                .lineLimit(1)

            Spacer()

            if (unreadCounts[feed.id] ?? 0) > 0 {
                Text(verbatim: "\(unreadCounts[feed.id] ?? 0)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(waveAccentFill)
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 4)
    }

    private func folderRow(_ folder: Folder) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.system(size: 16))
                .foregroundStyle(Color(hex: folder.colorHex))
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .chromeFont(fontFamily, size: 15)
                    .foregroundStyle(.primary)
                // Labelled instead of a bare grey number (DES-0013).
                Text("\(folder.feeds?.count ?? 0) Feeds")
                    .chromeFont(fontFamily, size: 13)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            let folderUnread = FeedLocalUnread.folderSum(folder, counts: unreadCounts)
            if folderUnread > 0 {
                Text(verbatim: "\(folderUnread)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.onAccent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(waveAccentFill)
                    .clipShape(Capsule())
                    .accessibilityLabel(Text("\(folderUnread) ungelesen"))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        // Visual highlight when a feed is dragged over this folder
        .overlay {
            if folderDropTargetID == folder.id {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(hex: folder.colorHex), lineWidth: 2)
                    .padding(-4)
            }
        }
        .scaleEffect(folderDropTargetID == folder.id ? 1.02 : 1.0)
        .animation(DesignTokens.LiquidGlass.controlStateAnimation, value: folderDropTargetID)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func showTabBarIfNeeded() {
        if !isTabBarVisible.wrappedValue {
            withAnimation(DesignTokens.LiquidGlass.tabBarAnimation) {
                isTabBarVisible.wrappedValue = true
            }
        }
    }

    // MARK: - Refresh

    private func refreshAllFeeds() async {
        guard let feedManager else { return }
        isRefreshing = true
        let result = await feedManager.refreshAllFeedsWithResult(feeds: feeds)
        isRefreshing = false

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
            showRefreshToast = true
        }

        UINotificationFeedbackGenerator().notificationOccurred(refreshToastIsError ? .warning : .success)

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                showRefreshToast = false
            }
        }
    }

    // MARK: - Drop Handlers

    private func handleDropOnFolder(items: [String], folder: Folder) -> Bool {
        guard let droppedID = items.first,
              let droppedUUID = UUID(uuidString: droppedID),
              let feed = feeds.first(where: { $0.id == droppedUUID }) else {
            return false
        }

        // Don't drop if already in this folder
        if feed.folder?.id == folder.id { return false }

        withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
            feed.folder = folder
            modelContext.save(.userAction, "drop feed on folder", center: saveFailures)
        }

        // Haptic feedback
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return true
    }

    private func handleDropOnFeed(items: [String], targetFeed: RSSFeed) -> Bool {
        guard let droppedID = items.first,
              let droppedUUID = UUID(uuidString: droppedID),
              let droppedFeed = feeds.first(where: { $0.id == droppedUUID }),
              droppedFeed.id != targetFeed.id else {
            return false
        }

        // If dragged feed was in a folder, remove it first
        if droppedFeed.folder != nil {
            droppedFeed.folder = nil
        }

        reorderFeed(droppedFeed, relativeTo: targetFeed)
        return true
    }

    // MARK: - Reorder Logic

    private func reorderFeed(_ draggedFeed: RSSFeed, relativeTo targetFeed: RSSFeed) {
        let sortedFeeds = feedsWithoutFolder.sorted { $0.sortOrder < $1.sortOrder }

        guard let fromIndex = sortedFeeds.firstIndex(where: { $0.id == draggedFeed.id }),
              let toIndex = sortedFeeds.firstIndex(where: { $0.id == targetFeed.id }) else {
            return
        }

        withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
            var updatedFeeds = sortedFeeds
            let movedFeed = updatedFeeds.remove(at: fromIndex)
            updatedFeeds.insert(movedFeed, at: toIndex)

            for (index, feed) in updatedFeeds.enumerated() {
                feed.sortOrder = index
            }

            modelContext.save(.userAction, "reorder feeds", center: saveFailures)
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func moveFolders(from source: IndexSet, to destination: Int) {
        var sortedFolders = folders.sorted { $0.sortOrder < $1.sortOrder }
        sortedFolders.move(fromOffsets: source, toOffset: destination)

        for (index, folder) in sortedFolders.enumerated() {
            folder.sortOrder = index
        }

        modelContext.save(.userAction, "reorder folders", center: saveFailures)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Discover Recommendations

    private func loadRecommendations() {
        let engine = FeedRecommendationEngine()
        let subscribedURLs = Set(feeds.map { $0.url.absoluteString })

        let profileDescriptor = FetchDescriptor<ReadingProfile>()
        if let profile = try? modelContext.fetch(profileDescriptor).first {
            recommendedFeeds = engine.recommendations(profile: profile, subscribedFeedURLs: subscribedURLs, limit: 6)
        } else {
            recommendedFeeds = engine.freshRecommendations(subscribedFeedURLs: subscribedURLs, limit: 6)
        }
    }

    private func subscribeToRecommendedFeed(_ recommended: RecommendedFeed) {
        guard let feedManager, let url = URL(string: recommended.url) else { return }

        // Optimistic UI: remove the card immediately so the user sees
        // instant feedback and can move on. Restore on failure.
        let removedSnapshot = recommendedFeeds
        withAnimation(.easeOut(duration: 0.2)) {
            recommendedFeeds.removeAll { $0.url == recommended.url }
        }

        Task {
            do {
                _ = try await feedManager.addFeed(url: url)
                presentSubscribeToast(
                    message: String(localized: "\(recommended.title) abonniert"),
                    isError: false
                )
                // Re-run normalisation against the now-updated `feeds`
                // @Query so other recommendations from the same source
                // also drop out.
                loadRecommendations()
            } catch {
                // Restore the card so the user can retry.
                withAnimation(.easeIn(duration: 0.2)) {
                    recommendedFeeds = removedSnapshot
                }
                presentSubscribeToast(
                    message: FeedError.classify(error).errorDescription
                        ?? String(localized: "Abonnieren fehlgeschlagen"),
                    isError: true
                )
            }
        }
    }

    private func presentSubscribeToast(message: String, isError: Bool) {
        refreshToastMessage = message
        refreshToastIsError = isError
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            showRefreshToast = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.0))
            withAnimation(.easeOut(duration: 0.25)) {
                showRefreshToast = false
            }
        }
    }
}
