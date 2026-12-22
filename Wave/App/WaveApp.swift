import AppIntents
import SwiftUI
import SwiftData
import os
import os.lock

@main
struct WaveApp: App {
    private static let syncPolicyMigrationCurrentVersion = 1

    /// Process-once guard for the duplicate-article backfill.
    ///
    /// On iPad/macOS multi-window setups, every scene triggers `.onAppear`,
    /// which would otherwise spawn the backfill once per window. This lock-
    /// guarded Bool atomically lets the first caller through and bails on
    /// every subsequent scene for the lifetime of the process.
    private static let backfillLaunched = OSAllocatedUnfairLock<Bool>(initialState: false)

    @State private var appContainerRuntime: AppContainerRuntime
    @State private var iCloudMonitor = ICloudSyncMonitor()
    // Outside the `.id(generation)` remount: a sync reload mid-onboarding
    // must not send the person back to the first page.
    @State private var onboardingSession = OnboardingSession()
    @State private var pendingFeedImport: PendingFeedImport?
    private let isRunningTests = Constants.Runtime.isRunningTests
    private let isIsolatedUITestLaunch: Bool
    private var skipPersistentSideEffects: Bool { isRunningTests || isIsolatedUITestLaunch }
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Configure Firebase
        // FirebaseApp.configure() // Uncomment when Firebase SDK is added

        let runningTests = Constants.Runtime.isRunningTests
        #if DEBUG
        let isolatedUITestLaunch = UITestLaunchOptions.isIsolatedInMemoryLaunch(isRunningTests: runningTests)
        #else
        let isolatedUITestLaunch = false
        #endif
        self.isIsolatedUITestLaunch = isolatedUITestLaunch

        if !isolatedUITestLaunch {
            SyncMigrationManager.performStartupMigrationIfNeeded()
        }

        // Configure URL cache for better image and feed caching
        // 50MB memory, 200MB disk
        URLCache.shared = URLCache(
            memoryCapacity: Constants.URLCacheSize.memoryCapacity,
            diskCapacity: Constants.URLCacheSize.diskCapacity
        )

        if !isolatedUITestLaunch {
            // UserDefaults-only policy must land before the first container:
            // pending wipe and an explicit Apple-unlink both need CloudKit off,
            // otherwise this process opens a CloudKit stack against a local policy.
            SyncPolicyLaunch.prepareDefaultsBeforeContainer()
        }

        // Shared process-wide container — App Intents resolve the same
        // instance via ModelContainerFactory.current, so app and intents
        // never operate on two containers over the same store files.
        let initialContainer = ModelContainerFactory.current
        _appContainerRuntime = State(initialValue: AppContainerRuntime(initialContainer: initialContainer))

        if !runningTests {
            if !isolatedUITestLaunch {
                DataResetManager.performPendingLocalWipeIfNeeded(container: initialContainer)
                applyAppleLinkedSyncPolicyMigration(using: initialContainer)
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("WAVE_PERF_SEED") {
                let seederContext = ModelContext(initialContainer)
                let seeder = PerformanceSeeder(modelContext: seederContext)
                seeder.seedIfNeeded()
                seeder.seedListScenariosIfNeeded()
                seeder.writeStatusReport()
            }
            if ProcessInfo.processInfo.arguments.contains(DemoSeeder.launchArgument) {
                DemoSeeder.runFromLaunch(container: initialContainer)
            }
            UITestLaunchOptions.runFromLaunch(container: initialContainer)
            #endif
        }

        // Register App Intents store dependencies.
        // One `CurrentContainerArticleStore` instance serves both roles —
        // it is Sendable and re-resolves `ModelContainerFactory.current` on
        // every call, so it stays correct after an iCloud-sync reload.
        let intentStore = CurrentContainerArticleStore()
        AppDependencyManager.shared.add(dependency: intentStore)

        // Summarizer dependency for SummarizeArticleIntent — separate
        // concrete type so AppDependencyManager keys on the right metatype.
        let intentSummarizer = CurrentContainerArticleSummarizer()
        AppDependencyManager.shared.add(dependency: intentSummarizer)

        // Skip app lifecycle side effects during unit tests and isolated UI-test launches.
        if !runningTests && !isolatedUITestLaunch {
            BackgroundRefreshManager.shared.registerBackgroundTasks()
            PerformanceSignpost.beginColdLaunch()
        }
    }

    @AppStorage(Constants.UserDefaultsKeys.appearanceMode) private var appearanceMode: String = "system"
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var theme: ReadingTheme = .light
    @AppStorage(Constants.UserDefaultsKeys.appAccentPreset) private var accentPresetRaw: String = AppAccentPreset.default.rawValue

    private var accentPreset: AppAccentPreset {
        AppAccentPreset.resolved(storedRawValue: accentPresetRaw)
    }

    private var colorScheme: ColorScheme? {
        switch appearanceMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                showsLaunchSplash: ContentView.showsLaunchSplash(
                    containerGeneration: appContainerRuntime.generation
                )
            )
                .id(appContainerRuntime.generation)
                // Hot Reload für Agenten: nur DEBUG im iOS-Simulator mit dem Startwerkzeug, sonst wirkungslos.
                .hotReloadHost()
                .environment(appContainerRuntime)
                .environment(onboardingSession)
                .environment(iCloudMonitor)
                .preferredColorScheme(colorScheme)
                .tint(accentPreset.tintColor)
                .environment(\.waveAccentFill, accentPreset.fillColor)
                .modifier(AppearanceAutoSyncModifier(
                    appearanceMode: appearanceMode,
                    theme: $theme
                ))
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase != .inactive && !skipPersistentSideEffects {
                        ArticleSpotlightIndexer.requestSync()
                    }
                }
                .onAppear {
                    if !skipPersistentSideEffects {
                        BackgroundRefreshManager.shared.scheduleNextRefresh()
                        // ATS hardening (Release2.0) makes plain-HTTP
                        // feed URLs fail. One-shot upgrade for every
                        // legacy subscription stored in the local DB
                        // so users coming from older builds don't have
                        // to manually re-add each feed.
                        let context = ModelContext(appContainerRuntime.modelContainer)
                        let feedManager = FeedManager(modelContext: context)
                        let migrated = feedManager.migrateLegacyHTTPFeedsToHTTPS()
                        if migrated > 0 {
                            Logger.feed.info("Migrated \(migrated) legacy HTTP feed URLs to HTTPS on launch")
                        }
                        do {
                            try FeedLocalUnread.backfillMissing(in: context)
                        } catch {
                            Logger.feed.error("FeedLocalUnread backfill failed: \(error.localizedDescription, privacy: .public)")
                        }
                    }
                    launchBackfillIfNeeded()
                }
                .task {
                    guard !skipPersistentSideEffects else { return }
                    await ICloudWipeCoordinator.completePendingExportIfNeeded(
                        runtime: appContainerRuntime
                    )
                }
                .onOpenURL { url in
                    Logger.feed.info("onOpenURL: \(url.absoluteString, privacy: .public)")
                    if let pending = FeedImportRouter.route(url: url) {
                        pendingFeedImport = pending
                    }
                }
                .sheet(item: $pendingFeedImport) { pending in
                    FeedImportConfirmView(pending: pending) { _ in
                        pendingFeedImport = nil
                    }
                }
                // View level, not on the scene: a scene-level container is
                // fixed at launch, so after an in-session sync activation the
                // whole UI kept reading the old store while restore and sync
                // wrote to the new one (profile showed „Reader“ until relaunch).
                // Re-evaluated with `generation`, so it follows every reload.
                .modelContainer(appContainerRuntime.modelContainer)
        }
    }

    /// Spawn the duplicate-article backfill on a background `@ModelActor`,
    /// at most once per process. The static `backfillLaunched` lock makes
    /// the read-and-flip atomic, so even when several scenes call this
    /// simultaneously only the first one wins. The actual work runs inside
    /// `BackfillExecutor`, which owns its own non-main `ModelContext`, so
    /// the SwiftData fetch + dedup loop never touches the MainActor.
    private func launchBackfillIfNeeded() {
        guard !skipPersistentSideEffects else { return }
        let shouldLaunch = WaveApp.backfillLaunched.withLock { didLaunch in
            if didLaunch { return false }
            didLaunch = true
            return true
        }
        guard shouldLaunch else { return }
        let container = appContainerRuntime.modelContainer
        Task.detached(priority: .background) {
            await BackfillExecutor(modelContainer: container).run()
        }
    }

    @MainActor
    private func applyAppleLinkedSyncPolicyMigration(using modelContainer: ModelContainer) {
        let defaults = UserDefaults.standard
        let storedVersion = defaults.integer(forKey: Constants.UserDefaultsKeys.syncPolicyMigrationVersion)

        let context = ModelContext(modelContainer)
        let accountManager = AccountManager(modelContext: context)

        let policyWasCorrected = (try? accountManager.enforceAppleLinkedSyncPolicy()) ?? false
        SyncPolicyLaunch.reconcileRestartFlag(
            policyWasCorrectedAfterContainerBuild: policyWasCorrected,
            defaults: defaults
        )

        if storedVersion < Self.syncPolicyMigrationCurrentVersion {
            defaults.set(Self.syncPolicyMigrationCurrentVersion, forKey: Constants.UserDefaultsKeys.syncPolicyMigrationVersion)
        }
    }
}

// MARK: - Appearance Auto-Sync

/// Watches the system color scheme and keeps `readingTheme` in sync when the user
/// has selected "system" appearance mode. Without this, an iOS scheduled
/// light/dark transition (e.g. sunset) leaves the reading theme stuck on its old
/// value because no view in the tree was observing the colorScheme change while
/// the user wasn't on the ThemePickerView screen.
private struct AppearanceAutoSyncModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let appearanceMode: String
    @Binding var theme: ReadingTheme

    func body(content: Content) -> some View {
        content
            .onChange(of: colorScheme) { _, newScheme in
                syncTheme(to: newScheme)
            }
            .onAppear {
                // Catch the case where the system mode changed while the app was
                // suspended in the background — onChange won't fire on resume.
                syncTheme(to: colorScheme)
            }
    }

    private func syncTheme(to scheme: ColorScheme) {
        // Only auto-sync when the user defers to the system. Manual light/dark
        // overrides should leave the reading theme alone.
        guard appearanceMode == "system" else { return }

        let isDark = scheme == .dark
        guard theme.isDark != isDark else { return }

        withAnimation(.easeInOut(duration: 0.3)) {
            theme = isDark ? .dark : .light
        }
    }
}

