import SwiftUI
import SwiftData


struct SearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var feeds: [RSSFeed]
    @Query private var folders: [Folder]

    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @State private var feedManager: FeedManager?
    @State private var searchManager: SearchManager?
    @State private var searchQuery: String = ""
    @State private var searchResults: [SearchResult] = []
    @State private var searchTask: Task<Void, Never>?
    @State private var isSearching = false
    @FocusState private var isSearchFocused: Bool

    // Filters
    @State private var selectedFeed: RSSFeed?
    @State private var selectedFolder: Folder?
    @State private var selectedReadStatus: SearchFilters.ReadStatus = .all
    @State private var starredOnly = false
    @State private var downloadedOnly = false
    @State private var selectedDateRange: SearchFilters.DateRange = .all
    @State private var showFilters = false
    @Namespace private var searchGlassNamespace

    private var currentFilters: SearchFilters {
        SearchFilters(
            feed: selectedFeed,
            folder: selectedFolder,
            readStatus: selectedReadStatus,
            starredOnly: starredOnly,
            downloadedOnly: downloadedOnly,
            dateRange: selectedDateRange
        )
    }

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: 0) {
                    // Search Bar
                    VStack(spacing: DesignTokens.Spacing.md) {
                        WaveGlassControlCluster(spacing: DesignTokens.Spacing.md) {
                            // Filter Toggle
                            Button {
                                isSearchFocused = false
                                withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                                    showFilters.toggle()
                                }
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.sm) {
                                    Image(systemName: showFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                                        .font(.callout)
                                        .contentTransition(.symbolEffect(.replace))
                                    Text("Filter")
                                        .font(DesignTokens.Typography.label)
                                    Spacer()
                                    if currentFilters.hasActiveFilters {
                                        GlassBadge(count: currentFilters.activeFilterCount)
                                    }
                                }
                                .foregroundStyle(DesignTokens.Colors.accent)
                                .padding(DesignTokens.Spacing.lg)
                            }
                            .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md))
                            .waveGlassMorphID("search.filterToggle", in: searchGlassNamespace)
                            .animation(DesignTokens.LiquidGlass.controlStateAnimation, value: showFilters)
                            .accessibilityLabel(String(localized: "Filter"))
                            .accessibilityHint(currentFilters.hasActiveFilters ? String(localized: "\(currentFilters.activeFilterCount) Filter aktiv") : String(localized: "Keine Filter aktiv"))
                        }

                        // Filters Panel
                        if showFilters {
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                                // Feed Filter
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                                    Text("Feed")
                                        .font(DesignTokens.Typography.caption)
                                        .foregroundStyle(.secondary)

                                    Picker("Feed", selection: $selectedFeed) {
                                        Text("Alle Feeds").tag(nil as RSSFeed?)
                                        ForEach(feeds) { feed in
                                            Text(feed.title).tag(feed as RSSFeed?)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                }

                                // Read Status Filter
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                                    Text("Status")
                                        .font(DesignTokens.Typography.caption)
                                        .foregroundStyle(.secondary)

                                    Picker("Status", selection: $selectedReadStatus) {
                                        Text("Alle").tag(SearchFilters.ReadStatus.all)
                                        Text("Gelesen").tag(SearchFilters.ReadStatus.read)
                                        Text("Ungelesen").tag(SearchFilters.ReadStatus.unread)
                                    }
                                    .pickerStyle(.segmented)
                                }

                                // Date Range Filter
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                                    Text("Zeitraum")
                                        .font(DesignTokens.Typography.caption)
                                        .foregroundStyle(.secondary)

                                    Picker("Zeitraum", selection: $selectedDateRange) {
                                        Text("Gesamt").tag(SearchFilters.DateRange.all)
                                        Text("Heute").tag(SearchFilters.DateRange.today)
                                        Text("Diese Woche").tag(SearchFilters.DateRange.thisWeek)
                                        Text("Dieser Monat").tag(SearchFilters.DateRange.thisMonth)
                                    }
                                    .pickerStyle(.segmented)
                                }

                                // Toggle Filters
                                VStack(spacing: DesignTokens.Spacing.md) {
                                    Toggle("Nur Favoriten", isOn: $starredOnly)
                                        .font(DesignTokens.Typography.body)

                                    Toggle("Nur Heruntergeladene", isOn: $downloadedOnly)
                                        .font(DesignTokens.Typography.body)
                                }

                                // Clear Filters Button
                                GlassButton(String(localized: "Filter zurücksetzen"), icon: "xmark.circle", style: .destructive) {
                                    clearFilters()
                                }

                                // Done Button to collapse filters
                                Button {
                                    withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                                        showFilters = false
                                    }
                                } label: {
                                    Text("Fertig")
                                        .font(DesignTokens.Typography.label)
                                        .foregroundStyle(DesignTokens.Colors.accent)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }
                            .padding(DesignTokens.Spacing.lg)
                            .background {
                                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg, style: .continuous)
                                    .fill(Color(.systemBackground).opacity(0.86))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg, style: .continuous)
                                            .stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                                    }
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
                            .waveGlassMorphID("search.filterPanel", in: searchGlassNamespace)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel(String(localized: "Filter-Panel"))
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)

                    // Results — keep prior results visible while a search is
                    // in flight so scroll position and list identity survive
                    // debounce / keystrokes.
                    if isSearching && searchResults.isEmpty && !searchQuery.isEmpty {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .frame(maxWidth: .infinity)
                            .padding(.top, DesignTokens.Spacing.xxxxl)
                    } else if searchQuery.isEmpty && searchResults.isEmpty {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: String(localized: "Artikel durchsuchen"),
                            subtitle: String(localized: "Gib Suchbegriffe ein, um alle deine Artikel zu durchsuchen.")
                        )
                        .padding(.top, DesignTokens.Spacing.xxxxl)
                    } else if searchResults.isEmpty && !searchQuery.isEmpty {
                        ContentUnavailableView.search(text: searchQuery)
                            .padding(.top, DesignTokens.Spacing.xxxxl)
                    } else {
                        VStack(spacing: 0) {
                            // Results Count
                            HStack {
                                Text("\(searchResults.count) results")
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundStyle(.secondary)
                                if isSearching {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, DesignTokens.Spacing.lg)
                            .padding(.vertical, DesignTokens.Spacing.sm)

                            // Articles List
                            LazyVStack(spacing: DesignTokens.Spacing.md) {
                                ForEach(searchResults) { result in
                                    ArticleRowNavigation(article: result.article) {
                                        SearchResultRow(result: result)
                                            .padding(DesignTokens.Spacing.lg)
                                            .background {
                                                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg, style: .continuous)
                                                    .fill(Color(.systemBackground).opacity(0.86))
                                                    .overlay {
                                                        RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg, style: .continuous)
                                                            .stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                                                    }
                                            }
                                    }
                                    .articleSwipeActions(article: result.article, feedManager: feedManager)
                                }
                            }
                            .accessibilityIdentifier("search.resultsList")
                            .padding(.horizontal, DesignTokens.Spacing.lg)
                        }
                        .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
                    }
                }
            }
            .accessibilityIdentifier("search.root")
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Suche")
        .searchable(
            text: $searchQuery,
            placement: .automatic,
            prompt: Text("Search articles...")
        )
        .searchFocused($isSearchFocused)
        .onChange(of: searchQuery) { _, _ in scheduleSearch(debounce: true) }
        .onChange(of: selectedFeed) { _, _ in scheduleSearch(debounce: false) }
        .onChange(of: selectedFolder) { _, _ in scheduleSearch(debounce: false) }
        .onChange(of: selectedReadStatus) { _, _ in scheduleSearch(debounce: false) }
        .onChange(of: selectedDateRange) { _, _ in scheduleSearch(debounce: false) }
        .onChange(of: starredOnly) { _, _ in scheduleSearch(debounce: false) }
        .onChange(of: downloadedOnly) { _, _ in scheduleSearch(debounce: false) }
        .onAppear {
            if searchManager == nil {
                searchManager = SearchManager(modelContext: modelContext)
            }
            if feedManager == nil {
                feedManager = FeedManager(modelContext: modelContext)
            }
            // Sheet (iOS 18.6) and iPad detail (⌘F) open straight into typing.
            if searchQuery.isEmpty {
                isSearchFocused = true
            }
        }
    }

    /// Single funnel for both query and filter input changes. Cancels
    /// any in-flight task on every call and starts a new one whose
    /// snapshot of `(query, filters)` is checked twice before results
    /// commit:
    /// 1. `Task.isCancelled` — fast path for SwiftUI rapid input.
    /// 2. Fingerprint match — defense in depth in case the cancellation
    ///    handle was already wired up to a no-longer-relevant task by
    ///    the time we resume.
    ///
    /// Closes the audit Performance finding "Filteränderungen starten
    /// neue Tasks ohne Task-Cancellation; stale guard prüft nur Query,
    /// nicht Filter."
    private func scheduleSearch(debounce: Bool) {
        searchTask?.cancel()

        guard !searchQuery.isEmpty else {
            searchResults = []
            isSearching = false
            return
        }

        let snapshotQuery = searchQuery
        let snapshotFilters = currentFilters
        let snapshotFingerprint = snapshotFilters.fingerprint
        isSearching = true

        searchTask = Task { @MainActor in
            if debounce {
                try? await Task.sleep(nanoseconds: Constants.Limits.searchDebounceNanoseconds)
                guard !Task.isCancelled else { return }
            }

            guard let searchManager else {
                isSearching = false
                return
            }

            let results = await searchManager.search(
                query: snapshotQuery,
                filters: snapshotFilters
            )

            // Cancellation can fire any time during the await.
            guard !Task.isCancelled else { return }

            // Fingerprint guard: even if cancellation didn't catch it,
            // make sure neither the query nor any filter dimension has
            // moved on while the detached search ran.
            guard
                searchQuery == snapshotQuery,
                currentFilters.fingerprint == snapshotFingerprint
            else { return }

            searchResults = results
            isSearching = false
        }
    }

    private func clearFilters() {
        selectedFeed = nil
        selectedFolder = nil
        selectedReadStatus = .all
        starredOnly = false
        downloadedOnly = false
        selectedDateRange = .all
        // Each filter `@State` onChange schedules a search; `scheduleSearch`
        // cancels the prior task, so only the last restart runs.
    }
}

// MARK: - Search Result Row with Highlighting

struct SearchResultRow: View {
    @Environment(\.locale) private var locale
    let result: SearchResult
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                if let feed = result.feed {
                    FeedFaviconView(feed: feed, size: 16, cornerRadius: 4)

                    Text(feed.title)
                        .chromeFont(fontFamily, size: 12)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if result.article.isStarred {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(.yellow)
                }
            }

            // Title with highlights
            HighlightedText(
                text: result.article.title,
                matches: result.titleMatches,
                fontSize: 17,
                fontWeight: .semibold
            )

            // Summary with highlights
            if let summary = result.article.summary {
                HighlightedText(
                    text: summary,
                    matches: result.summaryMatches,
                    fontSize: 15,
                    fontWeight: .regular
                )
                .lineLimit(3)
                .foregroundStyle(.secondary)
            }

            HStack {
                Text(ArticleRelativeTime.string(from: result.article.publishedAt, locale: locale))
                    .chromeFont(fontFamily, size: 13)
                    .foregroundStyle(.secondary)

                if !result.article.isRead {
                    Circle()
                        .fill(DesignTokens.Colors.accent)
                        .frame(width: 8, height: 8)
                }

                if result.article.isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
        }
    }
}

struct HighlightedText: View {
    let text: String
    let matches: [NSRange]
    let fontSize: CGFloat
    let fontWeight: Font.Weight
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    var body: some View {
        if matches.isEmpty {
            Text(text)
                .chromeFont(fontFamily, size: fontSize, weight: fontWeight)
        } else {
            Text(highlightedAttributedString)
                .chromeFont(fontFamily, size: fontSize, weight: fontWeight)
        }
    }

    private var highlightedAttributedString: AttributedString {
        var attributedString = AttributedString(text)

        for match in matches {
            if let range = Range(match, in: text),
               let attributedRange = attributedString.range(of: String(text[range])) {
                // Theme-aware highlight: pulls from `DesignTokens.Colors.accent`
                // so Dark Mode and Reader Themes adapt without the fixed-yellow
                // contrast issue the audit flagged. 0.28 opacity matches the
                // legacy yellow-0.4 contrast ratio against typical reader
                // backgrounds without saturating the orange brand color.
                attributedString[attributedRange].backgroundColor = DesignTokens.Colors.accent.opacity(0.28)
                attributedString[attributedRange].foregroundColor = .primary
            }
        }

        return attributedString
    }
}
