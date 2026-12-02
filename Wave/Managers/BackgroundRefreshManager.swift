import Foundation
import BackgroundTasks
import SwiftData
import Combine
import UserNotifications
import os

// Fix #5: Background Refresh Manager

@MainActor
@Observable
final class BackgroundRefreshManager {
    static let shared = BackgroundRefreshManager()

    enum BackgroundRefreshRunResult: Equatable {
        case success(refreshedFeeds: Int)
        case partialSuccess(refreshedFeeds: Int, failedFeeds: Int)
        case failed
        case skippedNoFeeds
    }

    private let taskIdentifier = Constants.BackgroundRefresh.taskIdentifier
    var lastRefreshDate: Date?
    var lastRefreshAttemptDate: Date?
    var lastRunResult: BackgroundRefreshRunResult?

    // Phase 5 Optimization: Cached model container for background refresh
    // Reused across multiple background refresh cycles within the same session
    private var cachedModelContainer: ModelContainer?

    var isBackgroundRefreshEnabled: Bool {
        didSet {
            guard isBackgroundRefreshEnabled != oldValue else { return }
            CloudPreferencesManager.shared.backgroundRefreshEnabled = isBackgroundRefreshEnabled
            if isBackgroundRefreshEnabled {
                scheduleNextRefresh()
            } else {
                cancelAllRefreshTasks()
            }
        }
    }

    private var cancellables = Set<AnyCancellable>()
    private var containerReloadObserverID: UUID?

    private init() {
        // Load user preference from shared local preferences manager.
        self.isBackgroundRefreshEnabled = CloudPreferencesManager.shared.backgroundRefreshEnabled
        self.lastRefreshDate = UserDefaults.standard.object(forKey: Constants.UserDefaultsKeys.lastBackgroundRefresh) as? Date
        self.lastRefreshAttemptDate = UserDefaults.standard.object(forKey: Constants.UserDefaultsKeys.lastBackgroundRefreshAttempt) as? Date

        containerReloadObserverID = ModelContainerFactory.addReloadObserver { [weak self] in
            self?.dropCachedModelContainer()
        }

        // Listen for preference changes dispatched inside the app.
        setupCloudChangeObserver()
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional —
    // cancellables are released by ARC after this returns.
    nonisolated deinit { }

    private func setupCloudChangeObserver() {
        NotificationCenter.default.publisher(for: .backgroundRefreshPreferenceChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                let updatedValue = CloudPreferencesManager.shared.backgroundRefreshEnabled
                if updatedValue != self.isBackgroundRefreshEnabled {
                    self.isBackgroundRefreshEnabled = updatedValue
                }
            }
            .store(in: &cancellables)
    }
    
    /// Register background refresh task with the system
    func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: taskIdentifier,
            using: nil
        ) { task in
            // The system gives us a `BGTask`; in practice it's always
            // the concrete subtype matching the registered identifier
            // (`BGAppRefreshTask` here), but force-casting would crash
            // the registration handler if Apple ever varies the
            // delivery contract. Fail soft instead.
            guard let refreshTask = task as? BGAppRefreshTask else {
                Logger.background.error("BG task arrived as unexpected type \(String(describing: type(of: task)), privacy: .public) — completing as failure")
                task.setTaskCompleted(success: false)
                return
            }
            Task {
                await self.handleBackgroundRefresh(task: refreshTask)
            }
        }
    }
    
    /// Schedule next background refresh
    func scheduleNextRefresh() {
        guard isBackgroundRefreshEnabled else { return }
        
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        
        // Schedule for 15 minutes from now (minimum interval)
        // iOS may delay this based on system conditions
        request.earliestBeginDate = Date(timeIntervalSinceNow: Constants.BackgroundRefresh.intervalSeconds)
        
        do {
            try BGTaskScheduler.shared.submit(request)
            Logger.background.info("Scheduled next background refresh")
        } catch {
            Logger.background.error("Failed to schedule background refresh: \(error.localizedDescription)")
        }
    }
    
    /// Cancel all pending background refresh tasks
    func cancelAllRefreshTasks() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
    }
    
    /// Handle background refresh task
    private func handleBackgroundRefresh(task: BGAppRefreshTask) async {
        // Schedule next refresh immediately
        scheduleNextRefresh()

        // Track attempted execution independently from successful execution
        let attemptDate = Date()
        lastRefreshAttemptDate = attemptDate
        UserDefaults.standard.set(attemptDate, forKey: Constants.UserDefaultsKeys.lastBackgroundRefreshAttempt)
        
        // Set task expiration handler
        task.expirationHandler = {
            task.setTaskCompleted(success: false)
        }
        
        // Perform the refresh
        let result = await performBackgroundRefresh()
        lastRunResult = result

        // Update last refresh date
        switch result {
        case .success, .partialSuccess:
            lastRefreshDate = Date()
            UserDefaults.standard.set(lastRefreshDate, forKey: Constants.UserDefaultsKeys.lastBackgroundRefresh)
        case .failed, .skippedNoFeeds:
            break
        }

        // Mark task as complete
        let isSuccessfulTaskResult: Bool
        switch result {
        case .success, .partialSuccess, .skippedNoFeeds:
            isSuccessfulTaskResult = true
        case .failed:
            isSuccessfulTaskResult = false
        }
        task.setTaskCompleted(success: isSuccessfulTaskResult)
    }
    
    /// Perform actual background refresh of feeds
    /// Phase 5 Optimization: Reuses cached ModelContainer to avoid repeated initialization
    private func performBackgroundRefresh() async -> BackgroundRefreshRunResult {
        do {
            // Phase 5: Reuse cached container or create new one.
            // Not routed through `ModelContainerFactory.current`: the
            // headless BGTask holds its own container for the task
            // lifetime. The cache is dropped on `reloadCurrent()` /
            // `setCurrent` via reload observers so a policy swap
            // never leaves two CloudKit stacks on the same store files.
            let modelContainer: ModelContainer
            if let cached = cachedModelContainer {
                modelContainer = cached
            } else {
                modelContainer = try ModelContainerFactory.makeModelContainer()
                cachedModelContainer = modelContainer
            }

            let context = ModelContext(modelContainer)
            
            // Fetch all feeds
            let descriptor = FetchDescriptor<RSSFeed>()
            let feeds = try context.fetch(descriptor)

            guard !feeds.isEmpty else {
                return .skippedNoFeeds
            }
            
            // Create feed manager
            let feedManager = FeedManager(modelContext: context)
            
            // Refresh up to N feeds (to avoid long background tasks)
            let feedsToRefresh = Array(feeds.prefix(Constants.BackgroundRefresh.maxFeedsPerRefresh))
            var successCount = 0
            var failureCount = 0

            for feed in feedsToRefresh {
                do {
                    try await feedManager.refreshFeed(feed)
                    successCount += 1
                } catch {
                    failureCount += 1
                    Logger.background.error("Failed to refresh feed '\(feed.title)': \(error.localizedDescription)")
                }
            }
            
            // Save changes
            try context.save()
            
            // Update app badge with total unread count
            await updateAppBadge(context: context)

            return Self.classifyRunResult(
                totalFeeds: feedsToRefresh.count,
                succeeded: successCount,
                failed: failureCount
            )

        } catch {
            Logger.background.error("Background refresh failed: \(error.localizedDescription)")
            return .failed
        }
    }

    static func classifyRunResult(totalFeeds: Int, succeeded: Int, failed: Int) -> BackgroundRefreshRunResult {
        guard totalFeeds > 0 else {
            return .skippedNoFeeds
        }
        if succeeded == totalFeeds {
            return .success(refreshedFeeds: succeeded)
        }
        if succeeded > 0 {
            return .partialSuccess(refreshedFeeds: succeeded, failedFeeds: failed)
        }
        return .failed
    }

    /// Drops the extra BGTask container so the next refresh opens a store
    /// that matches the current sync policy.
    func dropCachedModelContainer() {
        cachedModelContainer = nil
    }

    #if DEBUG
    var cachedModelContainerForTesting: ModelContainer? {
        get { cachedModelContainer }
        set { cachedModelContainer = newValue }
    }
    #endif
    
    /// Update app badge with unread article count (delegates to BadgeManager for preference check)
    private func updateAppBadge(context: ModelContext) async {
        await MainActor.run {
            BadgeManager.shared.updateAppBadge(totalUnread: FeedLocalUnread.total(in: context))
        }
    }
}
