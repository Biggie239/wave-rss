import Foundation

enum Constants {

    // MARK: - UserDefaults Keys

    enum UserDefaultsKeys {
        nonisolated static let useICloudSync = "useICloudSync"
        /// `StoreRecoveryOutcome` raw value from a launch that could not
        /// open the store (B-077); shown once, then removed.
        nonisolated static let storeRecoveryNotice = "storeRecoveryNotice"
        nonisolated static let spotlightSavedArticles = "spotlightSavedArticles"
        nonisolated static let spotlightCleanupPending = "spotlightCleanupPending"
        /// Explicit Apple-link mirror for launch, before SwiftData exists.
        /// Missing means unknown (legacy, or cleared by an iCloud wipe so
        /// the first container can stay CloudKit-on until export — B-011).
        nonisolated static let appleAccountLinked = "appleAccountLinked"
        nonisolated static let syncPolicyRestartRequired = "syncPolicyRestartRequired"
        nonisolated static let syncPolicyMigrationVersion = "syncPolicyMigrationVersion"
        nonisolated static let initialPullGuardCompletedPrefix = "initialPullGuardCompleted"
        /// Returning-user probe finished (adopted or background-complete) per Apple ID.
        nonisolated static let returningUserProbeCompletedPrefix = "returningUserProbeCompleted"
        /// Splash timed out; background adopt may still run per Apple ID.
        nonisolated static let returningUserProbeTimedOutPrefix = "returningUserProbeTimedOut"
        /// Set when a local reset must finish wiping feeds/folders on the
        /// next launch (CloudKit could not be detached in-session).
        nonisolated static let pendingLocalDataWipe = "pendingLocalDataWipe"
        /// Set after an iCloud wipe until a CloudKit export of the deletes
        /// has succeeded. Keeps `useICloudSync` on across launch so remote
        /// rows are not resurrected. Not allowlisted — set *after*
        /// `clearForLocalReset`.
        nonisolated static let pendingICloudDeleteExport = "pendingICloudDeleteExport"
        /// Wipe `Date()` snapshot paired with `pendingICloudDeleteExport`.
        /// Follow-up waits use this as `startedAfter` instead of `distantPast`.
        /// Not allowlisted — set *after* `clearForLocalReset`.
        nonisolated static let pendingICloudDeleteExportStartedAt = "pendingICloudDeleteExportStartedAt"
        nonisolated static let appearanceMode = "appearanceMode"
        nonisolated static let appAccentPreset = "appAccentPreset"
        nonisolated static let lastBackgroundRefresh = "lastBackgroundRefresh"
        nonisolated static let lastBackgroundRefreshAttempt = "lastBackgroundRefreshAttempt"
        nonisolated static let backgroundRefreshEnabled = "backgroundRefreshEnabled"
        nonisolated static let showUnreadBadge = "showUnreadBadge"
        nonisolated static let preferredLanguage = "preferredLanguage"
        nonisolated static let homeReadFilter = "homeReadFilter"
        nonisolated static let homeSortOrder = "homeSortOrder"
        nonisolated static let articleListSortOrder = "articleListSortOrder"
        nonisolated static let articleListFilter = "articleListFilter"
        nonisolated static let articleListDensity = "articleListDensity"
        /// iPad NavigationSplitView: three columns (default) vs two (list + push).
        nonisolated static let iPadColumnLayoutMode = "iPadColumnLayoutMode"
        /// Ideal sidebar width for iPad split (F-010); clamped on read.
        nonisolated static let iPadSidebarColumnWidth = "iPadSidebarColumnWidth"
        /// Ideal middle/content column width for iPad three-column (F-010).
        nonisolated static let iPadContentColumnWidth = "iPadContentColumnWidth"
        nonisolated static let savedSortOrder = "savedSortOrder"
        nonisolated static let savedFilter = "savedFilter"
        nonisolated static let feedListSortAlphabetically = "feedListSortAlphabetically"
        nonisolated static let readingTheme = "readingTheme"
        nonisolated static let readerFontFamily = "readerFontFamily"
        nonisolated static let readerDropCapEnabled = "readerDropCapEnabled"
        nonisolated static let recommendedFeedsIncludeEnglish = "recommendedFeedsIncludeEnglish"
        nonisolated static let duplicateArticleBackfillDone = "duplicateArticleBackfillDone"
        /// Current Daily Digest edition (JSON). Wiped on reset with the articles it points to.
        nonisolated static let dailyDigestEdition = "dailyDigestEdition"
        /// Folder the Daily Digest draws from; absent means all feeds.
        nonisolated static let dailyDigestSource = "dailyDigestSource"

        // MARK: - Local-reset scope

        /// Keys that survive a "Lokaler Reset" (and the full
        /// `deleteAllDataAndReset` path). Closes audit Data Layer
        /// finding "Lokaler Reset … UserDefaults-Wipe ist grob"
        /// where `removePersistentDomain` wiped everything
        /// indiscriminately — including migration markers (could
        /// re-trigger startup migration), language preference,
        /// and theme/font choices.
        ///
        /// Categories preserved (audit-balanced):
        /// - **Migration safety**: `syncPolicyMigrationVersion` so
        ///   startup migration does not re-fire after a content wipe.
        /// - **Display preferences**: language, appearance, theme,
        ///   reader font family / drop-cap, badge / tab dots —
        ///   unrelated to content; resetting them would feel like a
        ///   sudden visual regression.
        /// - **Sync / refresh toggles**: keys stay on the allowlist so
        ///   `clearForLocalReset` does not scramble them mid-flight;
        ///   a **local** reset still forces `useICloudSync = false`
        ///   afterward (see `DataResetManager.applyLocalResetDefaults`)
        ///   until the user links Apple again. Initial-pull guard keys
        ///   are intentionally *not* preserved — an empty local store
        ///   must re-wait for CloudKit after re-link.
        ///
        /// Anything NOT in this set is removed during a reset.
        /// Allowlist (not blocklist) is the fail-safe direction —
        /// new keys default to "wiped on reset" unless explicitly
        /// added here.
        nonisolated static let preservedOnLocalReset: Set<String> = [
            // Migration safety
            syncPolicyMigrationVersion,
            // Display preferences
            preferredLanguage,
            "AppleLanguages",                 // OS-level language override
            appearanceMode,
            appAccentPreset,
            readingTheme,
            readerFontFamily,
            readerDropCapEnabled,
            articleListDensity,
            iPadColumnLayoutMode,
            iPadSidebarColumnWidth,
            iPadContentColumnWidth,
            showUnreadBadge,
            // Sync policy + master toggles (local reset overrides sync off)
            useICloudSync,
            backgroundRefreshEnabled,
            // Spotlight: a reset must not undo the opt-out, and the cleanup
            // marker has to outlive the reset that set it.
            spotlightSavedArticles,
            spotlightCleanupPending
        ]

        /// Prefix allowlist for keys that survive a reset. Empty on
        /// purpose: `initialPullGuardCompleted*` must clear so the
        /// first-sync splash can re-arm after a full local wipe.
        nonisolated static let preservedPrefixesOnLocalReset: [String] = []

        /// Walks the full UserDefaults dictionary and removes every
        /// key that isn't in `preservedOnLocalReset` and doesn't
        /// match any prefix in `preservedPrefixesOnLocalReset`.
        nonisolated static func clearForLocalReset(_ defaults: UserDefaults = .standard) {
            for key in defaults.dictionaryRepresentation().keys {
                if preservedOnLocalReset.contains(key) { continue }
                if preservedPrefixesOnLocalReset.contains(where: { key.hasPrefix($0) }) { continue }
                defaults.removeObject(forKey: key)
            }
        }
    }

    // MARK: - iCloud

    enum ICloud {
        nonisolated static let containerIdentifier = "iCloud.icloud.buildingvibes.wave"
    }

    // MARK: - Background Refresh

    enum BackgroundRefresh {
        nonisolated static let taskIdentifier = "com.wave.reader.refresh"
        nonisolated static let intervalSeconds: TimeInterval = 15 * 60
        nonisolated static let maxFeedsPerRefresh = 10
    }

    // MARK: - Concurrency Limits

    enum Concurrency {
        nonisolated static let maxArticleExtraction = 5
        nonisolated static let maxImagePrefetch = 3
        nonisolated static let maxOGImageFetch = 5
        /// Visible card OG resolution — keep low so list scroll stays smooth
        /// while image-less rows (ESPN etc.) fill in gradually.
        nonisolated static let maxVisibleOGImageFetch = 2
        nonisolated static let maxFeedRefresh = 10
        /// First subscriptions after onboarding. Lower than a refresh:
        /// each new feed also resolves and warms its article images.
        nonisolated static let maxInitialFeedSeeding = 5
    }

    // MARK: - Content Limits

    enum Limits {
        nonisolated static let articlePruneDays = 30
        nonisolated static let maxImagePrefetchArticles = 20
        /// Safety ceiling for OG backfill after subscribe/refresh when a
        /// feed ships dozens of image-less items (e.g. ESPN). Concurrency
        /// (`Concurrency.maxOGImageFetch`) is the real rate limit; this
        /// only guards pathological feeds.
        nonisolated static let maxOGImageArticles = 100
        nonisolated static let htmlDetectionBytes = 500
        nonisolated static let searchDebounceNanoseconds: UInt64 = 300_000_000
    }

    // MARK: - Article Card UI

    enum UI {
        /// Minimum cleaned-summary length before we render the preview block.
        /// Shorter strings (or those that just echo the title) are hidden so the
        /// card collapses to title-only instead of showing an awkward one-liner.
        nonisolated static let minSummaryCharacters = 80
        /// Hard cap for stored summary length — avoids paying for full HTML
        /// strips in equality checks and view rendering.
        nonisolated static let maxSummaryCharacters = 320
        /// Line cap for the summary preview text on the article card.
        nonisolated static let summaryLineLimit = 3
    }

    // MARK: - URL Cache

    enum URLCacheSize {
        nonisolated static let memoryCapacity = 50 * 1024 * 1024  // 50MB
        nonisolated static let diskCapacity = 200 * 1024 * 1024   // 200MB
    }

    // MARK: - Runtime

    enum Runtime {
        nonisolated static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    // MARK: - Images

    enum Images {
        /// Substrings that disqualify an HTML `<img>` URL from being used as an
        /// article hero image. Covers tracking pixels, generic site chrome
        /// (logos, badges, share buttons) and recurring promo banners such as
        /// the "Als bevorzugte Quelle auf Google" graphic that pollutes some
        /// German feeds. Matching is case-insensitive substring.
        ///
        /// We deliberately do **not** include a bare `"google"` token here —
        /// `googleusercontent.com` is the legitimate CDN behind Blogspot and a
        /// number of other publishers, so substring-matching `google` blocks
        /// real article art. The Caschy banner is caught by the more specific
        /// `"bevorzugte-quelle"` pattern, and `news.google.`/`google-news`
        /// catch the Google News promo links.
        ///
        /// `"logo"` is likewise **not** a bare substring here — tech-news
        /// publishers routinely run articles *about* logos, so real heroes like
        /// `gemini-omni-logo-1024x576.jpg` legitimately contain it. True site
        /// chrome is caught by `ImageFiltering.isChromeLogo`, which only rejects
        /// a filename stem that is exactly `logo` or ends in `-logo`/`_logo`.
        nonisolated static let promoImageDenyPatterns: [String] = [
            "1x1", "pixel", "tracking", "spacer", "blank",
            "icon", "avatar", "gravatar", "badge",
            "news.google.", "google-news", "googleads",
            "promoted", "partner", "bevorzugte-quelle",
            // GoogleWatchBlog: recurring "Als bevorzugte Quelle" banner +
            // vgwort.de "Zählpixel" tracking pixel inlined in every item.
            "googlebevorzugt", "vgwort",
            "feedburner", "share", "subscribe", "newsletter",
            "/ads/", "doubleclick", "amazon-adsystem",
            "data:image"
        ]
    }
}
