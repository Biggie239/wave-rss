import SwiftUI
import SwiftData
import OSLog

// MARK: - Views

enum AppTab: String, CaseIterable {
    case home
    case feeds
    case saved
    case settings
    case search

    /// Tabs shown in the iOS 18.6 fallback tab bar (no search tab — search is in overflow)
    static var fallbackTabs: [AppTab] { [.home, .feeds, .saved, .settings] }

    var displayName: String {
        switch self {
        case .home: return String(localized: "Home")
        case .feeds: return String(localized: "Feeds")
        case .saved: return String(localized: "Gespeichert")
        case .settings: return String(localized: "Einstellungen")
        case .search: return String(localized: "Suche")
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .feeds: return "newspaper.fill"
        case .saved: return "bookmark.fill"
        case .settings: return "gearshape.fill"
        case .search: return "magnifyingglass"
        }
    }
}

struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.modelContext) private var modelContext
    private let routeCenter = IntentRouteCenter.shared
    @State private var selectedTab: AppTab = .home
    @State private var isLandscape = false
    @State private var hingePhase = DuoHingePhase.unavailable
    @State private var layoutContinuity = LayoutContinuityStore()
    @State private var addFeedPresentation = AddFeedPresentation()
    @State private var dailyDigestPresentation = DailyDigestPresentation()
    @State private var scrollToTopTrigger = UUID()
    @State private var savedScrollToTopTrigger = UUID()
    @State private var homePath = NavigationPath()
    @State private var feedsPath = NavigationPath()
    @State private var savedPath = NavigationPath()
    @State private var settingsPath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var isTabBarVisible = true
    @State private var showGlobalSearch = false
    @State private var showSplash: Bool
    /// B-077: a corrupt store was replaced (persisted until seen) and/or
    /// this process runs on the in-memory last resort.
    @State private var storeReplaced = UserDefaults.standard.string(
        forKey: Constants.UserDefaultsKeys.storeRecoveryNotice
    ) == StoreRecoveryOutcome.replaced.rawValue
    @State private var dismissedInMemoryNotice = false
    /// This window's notice for failed saves (B-076).
    @State private var saveFailures = SaveFailureCenter()
    @State private var didBypassInitialSyncGuard = false
    @State private var isRunningInitialSyncGuard = false
    @State private var initialSyncGuardDeadline: UInt64?
    @Query private var feeds: [RSSFeed]
    @Query private var folders: [Folder]
    @Query private var users: [User]
    @Environment(OnboardingSession.self) private var onboardingSession

    init(showsLaunchSplash: Bool = true) {
        _showSplash = State(initialValue: showsLaunchSplash)
    }

    /// The splash belongs to app launch. A container reload remounts this
    /// view (new generation) and must not replay it over a running flow.
    static func showsLaunchSplash(containerGeneration: Int) -> Bool {
        containerGeneration == 0
    }

    private static let initialSyncGuardTimeoutNanoseconds: UInt64 = 8_000_000_000
    private static let initialSyncGuardPollingIntervalNanoseconds: UInt64 = 500_000_000

    var showOnboarding: Bool {
        guard let user = AccountManager.primaryUser(from: users) else { return true }
        return !user.hasCompletedOnboarding
    }

    private var currentUser: User? {
        AccountManager.primaryUser(from: users)
    }

    private var currentAppleUserID: String? {
        currentUser?.appleUserID
    }

    private var isICloudSyncEnabled: Bool {
        UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync)
    }

    private var showsInMemoryNotice: Bool {
        ModelContainerFactory.isRunningInMemory && !dismissedInMemoryNotice
    }

    private var showsStoreRecoveryNotice: Bool {
        storeReplaced || showsInMemoryNotice
    }

    /// Says everything that actually happened: moved aside, running
    /// without saving, or both.
    private var storeRecoveryMessage: String {
        var parts: [String] = []
        if storeReplaced {
            parts.append(String(localized: "Wave konnte einen Teil seiner gespeicherten Daten nicht lesen und hat ihn durch einen leeren Neuanfang ersetzt. Eine Kopie der alten Daten bleibt auf diesem Gerät. Feeds und Ordner, die schon über iCloud abgeglichen waren, kommen zurück, sobald der Abgleich wieder läuft. Zeigt Wave dich nicht mehr als mit Apple angemeldet, melde dich dafür in den Einstellungen wieder an."))
        }
        if showsInMemoryNotice {
            parts.append(String(localized: "Wave kann gerade nichts speichern. Änderungen gehen beim Beenden verloren. Starte Wave neu. Hilft das nicht, schaffe freien Speicherplatz auf dem Gerät."))
        }
        return parts.joined(separator: "\n\n")
    }

    private func dismissStoreRecoveryNotice() {
        UserDefaults.standard.removeObject(forKey: Constants.UserDefaultsKeys.storeRecoveryNotice)
        storeReplaced = false
        dismissedInMemoryNotice = true
    }

    private var isSyncPolicyRestartPending: Bool {
        UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
    }

    private var shouldShowInitialSyncGuard: Bool {
        guard !showOnboarding, !didBypassInitialSyncGuard, !isSyncPolicyRestartPending else { return false }
        return InitialSyncGuardManager.shouldRunGuard(
            appleUserID: currentAppleUserID,
            isICloudSyncEnabled: isICloudSyncEnabled,
            feedsCount: feeds.count,
            foldersCount: folders.count
        )
    }

    private var initialSyncGuardTaskID: String {
        "\(currentAppleUserID ?? "none")-\(shouldShowInitialSyncGuard ? "guard" : "idle")"
    }

    var body: some View {
        ZStack {
            Group {
                if showOnboarding {
                    OnboardingView()
                } else if shouldShowInitialSyncGuard {
                    InitialSyncSplashView()
                } else if usesPadSplit {
                    iPadContentView()
                        .environment(\.wavePadSplitShell, true)
                } else if usesPhoneTabs {
                    if #available(iOS 26.0, *) {
                        systemTabRoot
                            .tabBarMinimizeBehavior(.onScrollDown)
                    } else {
                        fallbackTabRoot
                    }
                } else {
                    // First frame: size class is still nil. Do not mount the
                    // compact tab graph or claim the intent as iPhone — iPad
                    // would otherwise lose the route after swapping to split view.
                    Color.clear
                        .accessibilityHidden(true)
                }
            }
            .ignoresSafeArea(.keyboard)
            .onChange(of: showOnboarding, initial: true) { _, isOnboarding in
                // Finished (or adopted) onboarding drops the draft so a later
                // local reset starts on the first page again.
                if !isOnboarding { onboardingSession.reset() }
                // The digest no longer goes away with Home, so it must not
                // stay open over a fresh onboarding.
                if isOnboarding { dailyDigestPresentation.isPresented = false }
            }
            .onAppear {
                BadgeManager.shared.updateAppBadge(totalUnread: FeedLocalUnread.total(in: modelContext))
            }
            .task(id: initialSyncGuardTaskID) {
                await runInitialSyncGuardIfNeeded()
            }
            .task(id: "\(currentAppleUserID ?? "none")-bg-adopt") {
                await runBackgroundProfileAdoptIfNeeded()
            }

            // Cinematic splash overlay
            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        // Above the shell swap, and inside the environment set below.
        .fullScreenCover(
            isPresented: $dailyDigestPresentation.isPresented,
            onDismiss: { dailyDigestPresentation.didDismiss(routeCenter: routeCenter) }
        ) {
            DailyDigestView()
                // Its readers survive the fold with the cover. Reported to the
                // store, they would also be restored on Home beneath it.
                .environment(\.layoutContinuity, nil)
                .onAppear { dailyDigestPresentation.didAppear() }
        }
        .environment(\.layoutContinuity, layoutContinuity)
        .environment(addFeedPresentation)
        .environment(dailyDigestPresentation)
        .saveFailureAlert(saveFailures)
        .alert(
            "Gespeicherte Daten nicht lesbar",
            isPresented: Binding(
                get: { showsStoreRecoveryNotice && !showSplash },
                set: { if !$0 { dismissStoreRecoveryNotice() } }
            )
        ) {
            Button("OK", role: .cancel) { dismissStoreRecoveryNotice() }
        } message: {
            Text(verbatim: storeRecoveryMessage)
        }
        .sheet(isPresented: $addFeedPresentation.isPresented) {
            AddFeedView()
                .waveSheetPresentationStyle()
        }
        .task {
            guard showSplash else { return }
            try? await Task.sleep(for: .seconds(1.9))
            withAnimation(.easeOut(duration: 0.4)) {
                showSplash = false
            }
        }
        // MARK: - Intent route observation (iPhone)
        // Watches IntentRouteCenter for a pending article navigation request
        // produced by TranslateArticleIntent (or any future article-routing
        // intent). On iPad the analogous wiring lives in iPadContentView.
        //
        // `initial: true` — fires once on first install of this modifier so a
        // route written during a cold launch (before this view's `.onChange`
        // observer was registered) is not silently dropped.
        //
        // Claim only on the phone tab shell. A nil first-frame size class must
        // not consume the one-shot claim before the iPad graph exists.
        .background {
            DuoHingeProbe { hingePhase = $0 }
        }
        .onGeometryChange(for: Bool.self, of: Self.windowIsLandscape) { isLandscape = $0 }
        .onChange(of: routeCenter.pendingArticleRoute, initial: true) { _, _ in
            attemptIPhoneArticleRouteClaim()
        }
        .onChange(of: dailyDigestPresentation.dismissalCount) { _, _ in
            attemptIPhoneArticleRouteClaim()
        }
        .onChange(of: shellSnapshot) { oldSnapshot, newSnapshot in
            // Book and the outer display share the phone stack. Widescreen open
            // and the iPad swap to the split and back.
            if CompactNavigationReset.shouldClearPaths(from: oldSnapshot, to: newSnapshot) {
                layoutContinuity.armRestoreFromOpenReader()
                clearCompactNavigationPaths()
                if !AppShellPolicy.usesPadSplit(newSnapshot) {
                    applyCompactContinuityIfNeeded()
                }
            }
            attemptIPhoneArticleRouteClaim()
        }
        .onChange(of: selectedTab, initial: true) { _, tab in
            guard usesPhoneTabs else { return }
            layoutContinuity.noteSection(tab)
        }
    }

    /// Duo reports `.phone` even when the inner display is regular-wide.
    private var interfaceIdiom: UIUserInterfaceIdiom {
        UIDevice.current.userInterfaceIdiom
    }

    private var shellSnapshot: AppShellSnapshot {
        AppShellSnapshot(
            horizontalSizeClass: sizeClass,
            isLandscape: isLandscape,
            idiom: interfaceIdiom,
            hinge: hingePhase
        )
    }

    private var usesPadSplit: Bool {
        AppShellPolicy.usesPadSplit(shellSnapshot)
    }

    private var usesPhoneTabs: Bool {
        AppShellPolicy.usesPhoneTabs(shellSnapshot)
    }

    private nonisolated static func windowIsLandscape(_ proxy: GeometryProxy) -> Bool {
        proxy.size.width > proxy.size.height
    }

    // MARK: - Intent route handling (iPhone)

    private func clearCompactNavigationPaths() {
        homePath = NavigationPath()
        feedsPath = NavigationPath()
        savedPath = NavigationPath()
        settingsPath = NavigationPath()
        searchPath = NavigationPath()
    }

    /// F-015 Slice 2 / reader-first: reopen the prior article on Home after
    /// Regular→Compact remount. Scroll comes back via `ReadingProgress`.
    private func applyCompactContinuityIfNeeded() {
        guard let articleID = LayoutContinuityHandoff.restoredArticleID(from: layoutContinuity) else {
            // No reader to bring back: stay on the section the split showed.
            selectedTab = layoutContinuity.lastSection
            return
        }

        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate { $0.id == articleID }
        )
        descriptor.fetchLimit = 1
        guard let article = try? modelContext.fetch(descriptor).first else { return }

        selectedTab = LayoutContinuityPolicy.preferredCompactTab
        // Report it even when the tab did not change, so the next swap
        // without a reader does not fall back to an older section.
        layoutContinuity.noteSection(LayoutContinuityPolicy.preferredCompactTab)
        homePath = NavigationPath()
        homePath.append(article)
    }

    private func attemptIPhoneArticleRouteClaim() {
        guard AppShellPolicy.usesPhoneTabs(shellSnapshot) else { return }
        guard let route = routeCenter.claimNavigation(forLayout: .compact) else { return }
        handleArticleRoute(route)
    }

    private func handleArticleRoute(_ route: ArticleRoute) {
        if dailyDigestPresentation.holdsBack(
            route,
            in: routeCenter,
            coveredArticleID: layoutContinuity.openArticleID
        ) { return }
        // If the target article is already visible in any open ReaderView
        // (including other scenes), skip the NavigationPath.append — it would
        // push a duplicate view. The existing ReaderView's .onChange observer
        // will consume the translate route.
        guard IntentRouteCenter.shouldNavigate(route: route, visibleArticleIDs: routeCenter.visibleArticleIDs) else {
            routeCenter.finishOpenRoute(route)
            Logger.intents.info("ContentView: article \(route.articleID, privacy: .public) already visible — skipping navigation push")
            return
        }
        let targetID = route.articleID
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        guard let article = try? modelContext.fetch(descriptor).first else {
            Logger.intents.warning("ContentView: article \(targetID, privacy: .public) not found — clearing route")
            routeCenter.pendingArticleRoute = nil
            return
        }
        selectedTab = .home
        homePath.append(article)
        routeCenter.finishOpenRoute(route)
        // Note: the translate flag is NOT cleared here.
        // ReaderView consumes the route (sets showTranslation + clears it)
        // once the article is visible.
    }

    @available(iOS 26.0, *)
    private var systemTabRoot: some View {
        TabView(selection: $selectedTab) {
            Tab(AppTab.home.displayName, systemImage: AppTab.home.icon, value: AppTab.home) {
                NavigationStack(path: $homePath) {
                    HomeView(scrollToTopTrigger: scrollToTopTrigger)
                        .articleReaderDestination()
                }
            }

            Tab(AppTab.feeds.displayName, systemImage: AppTab.feeds.icon, value: AppTab.feeds) {
                NavigationStack(path: $feedsPath) {
                    FeedsTabView()
                        .articleReaderDestination()
                        .feedArticleListDestination()
                        .feedsFolderDestination()
                }
            }

            Tab(AppTab.saved.displayName, systemImage: AppTab.saved.icon, value: AppTab.saved) {
                NavigationStack(path: $savedPath) {
                    SavedView(scrollToTopTrigger: savedScrollToTopTrigger)
                        .articleReaderDestination()
                }
            }

            Tab(AppTab.settings.displayName, systemImage: AppTab.settings.icon, value: AppTab.settings) {
                NavigationStack(path: $settingsPath) {
                    SettingsView()
                }
            }

            Tab(AppTab.search.displayName, systemImage: AppTab.search.icon, value: AppTab.search, role: .search) {
                NavigationStack(path: $searchPath) {
                    SearchView()
                        .articleReaderDestination()
                }
            }
        }
        .tabViewStyle(.tabBarOnly)
    }

    private var fallbackTabRoot: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                TabContent(
                    selectedTab: selectedTab,
                    scrollToTopTrigger: scrollToTopTrigger,
                    savedScrollToTopTrigger: savedScrollToTopTrigger,
                    homePath: $homePath,
                    feedsPath: $feedsPath,
                    savedPath: $savedPath,
                    settingsPath: $settingsPath,
                    isTabBarVisible: $isTabBarVisible
                )

                WaveLiquidGlassTabBar(selectedTab: $selectedTab, showGlobalSearch: $showGlobalSearch, onReselect: { tab in
                    switch tab {
                    case .home:
                        if !homePath.isEmpty {
                            homePath = NavigationPath()
                        } else {
                            scrollToTopTrigger = UUID()
                        }
                    case .feeds:
                        feedsPath = NavigationPath()
                    case .saved:
                        if !savedPath.isEmpty {
                            savedPath = NavigationPath()
                        } else {
                            savedScrollToTopTrigger = UUID()
                        }
                    case .settings:
                        settingsPath = NavigationPath()
                    case .search:
                        break
                    }
                })
                .padding(.horizontal, DesignTokens.Spacing.lg)
                .padding(.bottom, max(DesignTokens.Spacing.sm, geometry.safeAreaInsets.bottom * 0.35))
                .offset(y: isTabBarVisible ? 0 : 120)
                .opacity(isTabBarVisible ? 1 : 0)
                .allowsHitTesting(isTabBarVisible)
                .accessibilityHidden(!isTabBarVisible)
            }
        }
        .onChange(of: selectedTab) { _, _ in
            showTabBarIfNeeded()
        }
        .onChange(of: homePath.count) { _, newCount in
            if newCount == 0 {
                showTabBarIfNeeded()
            }
        }
        .onChange(of: feedsPath.count) { _, newCount in
            if newCount == 0 {
                showTabBarIfNeeded()
            }
        }
        .onChange(of: savedPath.count) { _, newCount in
            if newCount == 0 {
                showTabBarIfNeeded()
            }
        }
        .sheet(isPresented: $showGlobalSearch) {
            NavigationStack {
                SearchView()
                    .articleReaderDestination()
            }
        }
    }

    private func showTabBarIfNeeded() {
        guard !isTabBarVisible else { return }
        withAnimation(DesignTokens.LiquidGlass.tabBarAnimation) {
            isTabBarVisible = true
        }
    }

    @MainActor
    private func runInitialSyncGuardIfNeeded() async {
        guard shouldShowInitialSyncGuard else {
            isRunningInitialSyncGuard = false
            initialSyncGuardDeadline = nil
            return
        }
        guard !isRunningInitialSyncGuard else { return }

        isRunningInitialSyncGuard = true
        defer { isRunningInitialSyncGuard = false }

        let deadline = resolveInitialSyncGuardDeadline()
        while DispatchTime.now().uptimeNanoseconds < deadline {
            if Task.isCancelled { return }

            if feeds.count > 0 || folders.count > 0 {
                markInitialSyncGuardCompleted()
                _ = try? ProfileSyncService.applyCloudToLocalIfNeeded(in: modelContext)
                _ = try? ReturningUserProbeManager.adoptReturningUser(in: modelContext)
                return
            }

            try? await Task.sleep(nanoseconds: Self.initialSyncGuardPollingIntervalNanoseconds)
        }

        markInitialSyncGuardCompleted()
        didBypassInitialSyncGuard = true
        // Stille Nachübernahme: keep trying after splash (F-002).
        ReturningUserProbeManager.markTimedOutContinuing(appleUserID: currentAppleUserID)
    }

    @MainActor
    private func resolveInitialSyncGuardDeadline() -> UInt64 {
        if let initialSyncGuardDeadline {
            return initialSyncGuardDeadline
        }

        let createdDeadline = DispatchTime.now().uptimeNanoseconds + Self.initialSyncGuardTimeoutNanoseconds
        initialSyncGuardDeadline = createdDeadline
        return createdDeadline
    }

    @MainActor
    private func markInitialSyncGuardCompleted() {
        InitialSyncGuardManager.markGuardCompleted(appleUserID: currentAppleUserID)
        initialSyncGuardDeadline = nil
    }

    /// After splash timeout (or deferred sync activation), keep adopting
    /// cloud profile/feeds onto placeholders without blocking the UI.
    @MainActor
    private func runBackgroundProfileAdoptIfNeeded() async {
        guard !showOnboarding else { return }
        guard isICloudSyncEnabled else { return }
        guard !isSyncPolicyRestartPending else { return }
        guard ReturningUserProbeManager.isTimedOutContinuing(appleUserID: currentAppleUserID)
                || ReturningUserProbeManager.shouldRunProbe(
                    appleUserID: currentAppleUserID,
                    isICloudSyncEnabled: isICloudSyncEnabled,
                    syncPolicyRestartRequired: isSyncPolicyRestartPending
                ) else {
            // Still apply profile when Apple-linked even if probe completed,
            // so late CloudKit arrivals update placeholders.
            if currentAppleUserID != nil {
                _ = try? ProfileSyncService.applyCloudToLocalIfNeeded(in: modelContext)
            }
            return
        }

        // Poll a few times after appearing; then rely on feed @Query changes
        // via subsequent task re-runs when counts change… ContentView won't
        // re-run this task on feed changes. So loop briefly then exit.
        let deadline = DispatchTime.now().uptimeNanoseconds + ReturningUserProbeManager.timeoutNanoseconds
        while DispatchTime.now().uptimeNanoseconds < deadline {
            if Task.isCancelled { return }
            if (try? ReturningUserProbeManager.attemptBackgroundAdopt(in: modelContext)) == true {
                return
            }
            _ = try? ProfileSyncService.applyCloudToLocalIfNeeded(in: modelContext)
            try? await Task.sleep(nanoseconds: ReturningUserProbeManager.pollingIntervalNanoseconds)
        }

        // Window ended with no remote life — stop re-entering this poll.
        if !showOnboarding {
            ReturningUserProbeManager.markFinishedWithoutRemoteLife(appleUserID: currentAppleUserID)
        }
    }
}

private struct InitialSyncSplashView: View {
    var body: some View {
        ZStack {
            WaveBackground()

            VStack(spacing: DesignTokens.Spacing.lg) {
                ProgressView()
                    .scaleEffect(1.2)

                Text("Initialisiere Synchronisierung…")
                    .font(DesignTokens.Typography.label)
                    .multilineTextAlignment(.center)
            }
            .padding(DesignTokens.Spacing.xl)
            .glassCard()
            .padding(.horizontal, DesignTokens.Spacing.xxxxl)
        }
    }
}

struct TabContent: View {
    let selectedTab: AppTab
    let scrollToTopTrigger: UUID
    let savedScrollToTopTrigger: UUID
    @Binding var homePath: NavigationPath
    @Binding var feedsPath: NavigationPath
    @Binding var savedPath: NavigationPath
    @Binding var settingsPath: NavigationPath
    @Binding var isTabBarVisible: Bool

    var body: some View {
        Group {
            switch selectedTab {
            case .home:
                NavigationStack(path: $homePath) {
                    HomeView(scrollToTopTrigger: scrollToTopTrigger)
                        .articleReaderDestination()
                }
                .environment(\.tabBarVisibility, $isTabBarVisible)
            case .feeds:
                NavigationStack(path: $feedsPath) {
                    FeedsTabView()
                        .articleReaderDestination()
                        .feedArticleListDestination()
                        .feedsFolderDestination()
                }
                .environment(\.tabBarVisibility, $isTabBarVisible)
            case .saved:
                NavigationStack(path: $savedPath) {
                    SavedView(scrollToTopTrigger: savedScrollToTopTrigger)
                        .articleReaderDestination()
                }
                .environment(\.tabBarVisibility, $isTabBarVisible)
            case .settings:
                NavigationStack(path: $settingsPath) {
                    SettingsView()
                }
            case .search:
                EmptyView()
            }
        }
    }
}

struct WaveLiquidGlassTabBar: View {
    private enum Style {
        static let itemSpacing: CGFloat = 6
        static let horizontalInset: CGFloat = 10
        static let verticalInset: CGFloat = 10
        static let itemHeight: CGFloat = 64
        static let minHitHeight: CGFloat = 44
        static let iconSize: CGFloat = 20
        static let labelSize: CGFloat = 11
        static let labelMinimumScale: CGFloat = 0.8
        static let inactiveOpacity: CGFloat = 0.76
        static let activeScale: CGFloat = DesignTokens.LiquidGlass.activeControlScale
        static let switchSpring = DesignTokens.LiquidGlass.tabBarAnimation
    }

    @Binding var selectedTab: AppTab
    @Binding var showGlobalSearch: Bool
    var onReselect: ((AppTab) -> Void)?
    @Namespace private var activeTabPillNamespace

    var body: some View {
        HStack(spacing: Style.itemSpacing) {
            ForEach(AppTab.fallbackTabs, id: \.self) { tab in
                tabButton(for: tab)
            }
            searchButton
        }
        .padding(.horizontal, Style.horizontalInset)
        .padding(.vertical, Style.verticalInset)
        .waveLiquidGlass(tier: .chrome, shape: Capsule())
    }

    private var searchButton: some View {
        Button {
            showGlobalSearch = true
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: Style.iconSize, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(Style.inactiveOpacity))

                Text(AppTab.search.displayName)
                    .font(.system(size: Style.labelSize, weight: .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(Style.labelMinimumScale)
                    .foregroundStyle(Color.primary.opacity(Style.inactiveOpacity))
            }
            .frame(maxWidth: .infinity)
            .frame(height: Style.itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minHeight: Style.minHitHeight)
        .accessibilityLabel(AppTab.search.displayName)
    }

    private func tabButton(for tab: AppTab) -> some View {
        let isActive = selectedTab == tab

        return Button {
            if isActive {
                onReselect?(tab)
            } else {
                withAnimation(Style.switchSpring) {
                    selectedTab = tab
                }
            }
        } label: {
            ZStack {
                if isActive {
                    activePill
                }

                VStack(spacing: 4) {
                    Image(systemName: tab.icon)
                        .font(.system(size: Style.iconSize, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(Style.inactiveOpacity))
                        .scaleEffect(isActive ? Style.activeScale : 1.0)

                    Text(tab.displayName)
                        .font(.system(size: Style.labelSize, weight: isActive ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(Style.labelMinimumScale)
                        .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(Style.inactiveOpacity))
                }
                .zIndex(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Style.itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(minHeight: Style.minHitHeight)
        .accessibilityLabel(tab.displayName)
        .accessibilityHint(isActive ? String(localized: "Ausgewählt") : String(localized: "Tippe, um zu \(tab.displayName) zu wechseln"))
    }

    private var activePill: some View {
        Capsule()
            .waveLiquidGlassInteractivePill(active: true)
            .matchedGeometryEffect(id: "active_tab_pill", in: activeTabPillNamespace)
            .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
            .zIndex(0)
    }
}
