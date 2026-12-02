import Foundation
import UIKit
import UserNotifications
import Combine
import os

// MARK: - Badge Manager

@MainActor
class BadgeManager {
    static let shared = BadgeManager()

    private var cancellables = Set<AnyCancellable>()
    private var isSideEffectEnabled: Bool { !Constants.Runtime.isRunningTests }

    private init() {
        // Listen for in-app preference changes.
        if isSideEffectEnabled {
            setupCloudChangeObserver()
        }
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional.
    nonisolated deinit { }

    private func setupCloudChangeObserver() {
        NotificationCenter.default.publisher(for: .badgePreferenceChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Badge preference changed, clear if disabled.
                if !CloudPreferencesManager.shared.showUnreadBadge {
                    self?.clearBadge()
                }
            }
            .store(in: &cancellables)
    }

    /// Launch, feed updates, and background refresh. Never requests permission.
    func updateAppBadge(totalUnread: Int) {
        guard isSideEffectEnabled else { return }
        let wantsBadge = CloudPreferencesManager.shared.showUnreadBadge
        let count = wantsBadge ? max(totalUnread, 0) : 0
        badgeApplyTask?.cancel()
        badgeApplyTask = Task { @MainActor in
            await applyReconciledBadge(count: count, wantsBadge: wantsBadge)
        }
    }

    /// Settings toggle only. May show the system badge prompt. Does not write
    /// the icon or `showUnreadBadge`. The toggle applies the count only after
    /// it confirms this attempt is still the current one.
    func enableBadgesFromUserAction() async -> Bool {
        guard isSideEffectEnabled else { return false }
        badgeApplyTask?.cancel()
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        if Task.isCancelled { return false }
        let plan = AppBadgeAuthorizationPlan.userEnable(
            authorization: settings.authorizationStatus,
            badgeSetting: settings.badgeSetting
        )
        switch plan {
        case .apply:
            return true
        case .requestThenApply:
            let granted = await requestBadgeAuthorization()
            if Task.isCancelled || !granted { return false }
            let after = await UNUserNotificationCenter.current().notificationSettings()
            if Task.isCancelled { return false }
            return after.badgeSetting == .enabled
        case .skip:
            return false
        }
    }

    func clearBadge() {
        guard isSideEffectEnabled else { return }
        badgeApplyTask?.cancel()
        setBadgeCount(0)
    }

    private func requestBadgeAuthorization() async -> Bool {
        guard isSideEffectEnabled else { return false }
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.badge])
        } catch {
            Logger.badge.error("Badge authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private var badgeApplyTask: Task<Void, Never>?

    private func applyReconciledBadge(count: Int, wantsBadge: Bool) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let plan = AppBadgeAuthorizationPlan.reconcile(
            wantsBadge: wantsBadge,
            authorization: settings.authorizationStatus,
            badgeSetting: settings.badgeSetting
        )
        switch plan {
        case .apply:
            guard !Task.isCancelled else { return }
            setBadgeCount(count)
        case .requestThenApply:
            // Reconcile never prompts. A request plan here would be a bug.
            Logger.badge.error("Badge reconcile planned a prompt; skipping")
        case .skip:
            Logger.badge.info("Badge skipped; notification badge setting is not enabled")
        }
    }

    private func setBadgeCount(_ count: Int) {
        guard isSideEffectEnabled else { return }
        if #available(iOS 17.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(count) { error in
                if let error {
                    Logger.badge.error("setBadgeCount failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        } else {
            UIApplication.shared.applicationIconBadgeNumber = count
        }
    }
}

/// Whether a badge write applies a count, asks permission, or does nothing.
nonisolated enum AppBadgeAuthorizationPlan: Equatable {
    case apply
    case requestThenApply
    case skip

    /// Launch, refresh, and feed updates. Never requests authorization.
    static func reconcile(
        wantsBadge: Bool,
        authorization: UNAuthorizationStatus,
        badgeSetting: UNNotificationSetting
    ) -> AppBadgeAuthorizationPlan {
        decide(wantsBadge: wantsBadge, authorization: authorization, badgeSetting: badgeSetting, canPrompt: false)
    }

    /// Settings switch turning badges on. May request authorization once.
    static func userEnable(
        authorization: UNAuthorizationStatus,
        badgeSetting: UNNotificationSetting
    ) -> AppBadgeAuthorizationPlan {
        decide(wantsBadge: true, authorization: authorization, badgeSetting: badgeSetting, canPrompt: true)
    }

    private static func decide(
        wantsBadge: Bool,
        authorization: UNAuthorizationStatus,
        badgeSetting: UNNotificationSetting,
        canPrompt: Bool
    ) -> AppBadgeAuthorizationPlan {
        guard wantsBadge else { return .apply }
        if badgeSetting == .enabled { return .apply }
        if authorization == .notDetermined, canPrompt { return .requestThenApply }
        return .skip
    }
}

/// What the Settings switch should do after an enable attempt returns.
/// A grant that arrives after the switch was turned off, or after the task
/// was cancelled, must not write a badge.
nonisolated enum BadgeEnableResolution: Equatable {
    case apply
    case snapOff
    case ignore

    static func resolve(
        isCancelled: Bool,
        requestedGeneration: Int,
        currentGeneration: Int,
        granted: Bool
    ) -> BadgeEnableResolution {
        guard !isCancelled, requestedGeneration == currentGeneration else { return .ignore }
        return granted ? .apply : .snapOff
    }
}
