import Testing
import Foundation
@testable import Wave

/// Locks the contract of `Constants.UserDefaultsKeys.clearForLocalReset`.
/// Closes audit Data Layer finding "Lokaler Reset … UserDefaults-Wipe
/// ist grob" — the previous behavior wiped *everything*, including
/// migration markers (could re-trigger startup migration), language,
/// theme, and sync-policy choices.
///
/// Tests run against a private `UserDefaults(suiteName:)` so we never
/// mutate `.standard` and don't conflict with other suites in the test
/// run.
@MainActor
struct UserDefaultsResetScopeTests {

    private let suiteName = "com.buildingvibes.wave.tests.UserDefaultsResetScopeTests.\(UUID().uuidString)"
    private let suite: UserDefaults

    init() {
        UserDefaults().removePersistentDomain(forName: suiteName)
        suite = UserDefaults(suiteName: suiteName)!
    }

    // MARK: - Migration & sync safety markers must survive

    @Test func preservesMigrationVersionMarker() {
        suite.set(2, forKey: Constants.UserDefaultsKeys.syncPolicyMigrationVersion)
        suite.set("doomed", forKey: "homeReadFilter")

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.integer(forKey: Constants.UserDefaultsKeys.syncPolicyMigrationVersion) == 2)
        #expect(suite.string(forKey: "homeReadFilter") == nil)
    }

    @Test func keepsSpotlightOptOutAndPendingCleanup() {
        suite.set(false, forKey: Constants.UserDefaultsKeys.spotlightSavedArticles)
        suite.set(true, forKey: Constants.UserDefaultsKeys.spotlightCleanupPending)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.object(forKey: Constants.UserDefaultsKeys.spotlightSavedArticles) as? Bool == false)
        #expect(suite.bool(forKey: Constants.UserDefaultsKeys.spotlightCleanupPending))
    }

    @Test func clearsInitialPullGuardKeys() {
        // After a full local wipe the first-sync splash must re-arm.
        suite.set(true, forKey: "\(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix)_userA")
        suite.set(true, forKey: "\(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix)_userB")
        suite.set("doomed", forKey: "homeSortOrder")

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(!suite.bool(forKey: "\(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix)_userA"))
        #expect(!suite.bool(forKey: "\(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix)_userB"))
        #expect(suite.string(forKey: "homeSortOrder") == nil)
    }

    // MARK: - Display preferences must survive

    @Test func preservesLanguageAndAppleLanguages() {
        suite.set("de", forKey: Constants.UserDefaultsKeys.preferredLanguage)
        suite.set(["de"], forKey: "AppleLanguages")

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.string(forKey: Constants.UserDefaultsKeys.preferredLanguage) == "de")
        #expect(suite.array(forKey: "AppleLanguages") as? [String] == ["de"])
    }

    @Test func preservesAppearanceAndReaderTheme() {
        suite.set("dark", forKey: Constants.UserDefaultsKeys.appearanceMode)
        suite.set("sepia", forKey: Constants.UserDefaultsKeys.readingTheme)
        suite.set("serif", forKey: Constants.UserDefaultsKeys.readerFontFamily)
        suite.set(true, forKey: Constants.UserDefaultsKeys.readerDropCapEnabled)
        suite.set(AppAccentPreset.teal.rawValue, forKey: Constants.UserDefaultsKeys.appAccentPreset)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.string(forKey: Constants.UserDefaultsKeys.appearanceMode) == "dark")
        #expect(suite.string(forKey: Constants.UserDefaultsKeys.readingTheme) == "sepia")
        #expect(suite.string(forKey: Constants.UserDefaultsKeys.readerFontFamily) == "serif")
        #expect(suite.bool(forKey: Constants.UserDefaultsKeys.readerDropCapEnabled))
        #expect(suite.string(forKey: Constants.UserDefaultsKeys.appAccentPreset) == "teal")
    }

    @Test func preservesBadgePref() {
        suite.set(false, forKey: Constants.UserDefaultsKeys.showUnreadBadge)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(!suite.bool(forKey: Constants.UserDefaultsKeys.showUnreadBadge))
    }

    @Test func preservesArticleListDensity() {
        suite.set(ArticleListDensity.compact.rawValue, forKey: Constants.UserDefaultsKeys.articleListDensity)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.string(forKey: Constants.UserDefaultsKeys.articleListDensity) == ArticleListDensity.compact.rawValue)
    }

    @Test func preservesIPadColumnLayoutMode() {
        suite.set(IPadColumnLayoutMode.twoColumn.rawValue, forKey: Constants.UserDefaultsKeys.iPadColumnLayoutMode)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.string(forKey: Constants.UserDefaultsKeys.iPadColumnLayoutMode) == IPadColumnLayoutMode.twoColumn.rawValue)
    }

    @Test func preservesIPadColumnWidths() {
        suite.set(300.0, forKey: Constants.UserDefaultsKeys.iPadSidebarColumnWidth)
        suite.set(420.0, forKey: Constants.UserDefaultsKeys.iPadContentColumnWidth)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.double(forKey: Constants.UserDefaultsKeys.iPadSidebarColumnWidth) == 300.0)
        #expect(suite.double(forKey: Constants.UserDefaultsKeys.iPadContentColumnWidth) == 420.0)
    }

    // MARK: - Sync policy must survive

    @Test func preservesSyncPolicyAndBackgroundRefreshToggle() {
        suite.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        suite.set(false, forKey: Constants.UserDefaultsKeys.backgroundRefreshEnabled)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
        #expect(!suite.bool(forKey: Constants.UserDefaultsKeys.backgroundRefreshEnabled))
    }

    // MARK: - List/sort prefs are cleared

    @Test func clearsListAndSortPrefs() {
        suite.set("unread", forKey: Constants.UserDefaultsKeys.homeReadFilter)
        suite.set("date", forKey: Constants.UserDefaultsKeys.homeSortOrder)
        suite.set("date", forKey: Constants.UserDefaultsKeys.articleListSortOrder)
        suite.set("starred", forKey: Constants.UserDefaultsKeys.savedFilter)
        suite.set(true, forKey: Constants.UserDefaultsKeys.feedListSortAlphabetically)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.string(forKey: Constants.UserDefaultsKeys.homeReadFilter) == nil)
        #expect(suite.string(forKey: Constants.UserDefaultsKeys.homeSortOrder) == nil)
        #expect(suite.string(forKey: Constants.UserDefaultsKeys.articleListSortOrder) == nil)
        #expect(suite.string(forKey: Constants.UserDefaultsKeys.savedFilter) == nil)
        #expect(suite.object(forKey: Constants.UserDefaultsKeys.feedListSortAlphabetically) == nil)
    }

    @Test func clearsPendingICloudDeleteExport() {
        suite.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)
        suite.set(Date(), forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.object(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) == nil)
        #expect(suite.object(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt) == nil)
    }

    @Test func clearsAppleAccountLinkedMirror() {
        suite.set(true, forKey: Constants.UserDefaultsKeys.appleAccountLinked)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.object(forKey: Constants.UserDefaultsKeys.appleAccountLinked) == nil)
    }

    @Test func clearsTimestampsAndRestartMarker() {
        suite.set(Date(), forKey: Constants.UserDefaultsKeys.lastBackgroundRefresh)
        suite.set(Date(), forKey: Constants.UserDefaultsKeys.lastBackgroundRefreshAttempt)
        suite.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.object(forKey: Constants.UserDefaultsKeys.lastBackgroundRefresh) == nil)
        #expect(suite.object(forKey: Constants.UserDefaultsKeys.lastBackgroundRefreshAttempt) == nil)
        #expect(suite.object(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) == nil)
    }

    // MARK: - Unknown / future keys default to "cleared"

    @Test func clearsUnknownKeysFailSafe() {
        // The allowlist design means a new key added in a future
        // release that the developer forgets to opt-in to
        // preservation will be wiped on reset — preferable to
        // accidentally leaking per-user state across resets.
        suite.set("secret-data", forKey: "someFutureKeyNotInAllowlist")

        Constants.UserDefaultsKeys.clearForLocalReset(suite)

        #expect(suite.string(forKey: "someFutureKeyNotInAllowlist") == nil)
    }
}
