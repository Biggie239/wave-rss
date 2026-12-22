import Foundation
import Observation

// MARK: - ArticleRoute

/// A lightweight value that describes a pending in-app navigation request
/// produced by an App Intent.
///
/// **Contract:**
/// - The *intent* sets `IntentRouteCenter.shared.pendingArticleRoute` on the
///   MainActor from `perform()`.
/// - The *UI layer* (ContentView / iPadContentView) observes the property and
///   calls `claimNavigation(forLayout:)` once the size class is settled.
///   **Same layout:** first caller wins; later windows of that size class get
///   `nil` (Stage Manager). **Layout-kind change** (iPhone tabs ↔ iPad split
///   view) re-arms so a pending route is not stuck on a NavigationPath that
///   just unmounted. That is one window rotating, not a second winner for the
///   same graph. Two Stage Manager scenes with *different* size classes while
///   the route is still pending can each claim once; `shouldNavigate` still
///   skips a push when the article is already visible.
/// - `ReaderView` is the *consumer*: once it detects a route whose
///   `articleID` matches its own article it sets `showTranslation = true`
///   and clears `pendingArticleRoute` so the route fires exactly once.
nonisolated struct ArticleRoute: Equatable, Sendable {
    let articleID: UUID
    /// When `true` the destination `ReaderView` should trigger the system
    /// translation sheet immediately after appearing.
    let translate: Bool
}

/// Settled horizontal layout that owns the live `NavigationStack` graph.
///
/// Compact is the iPhone tab stacks; regular is the iPad split-view detail
/// stack. The first SwiftUI frame can report `horizontalSizeClass == nil`;
/// callers must not claim until the size class is one of these two values.
nonisolated enum IntentRouteLayoutKind: Equatable, Sendable {
    case compact
    case regular
}

// MARK: - IntentRouteCenter

/// Singleton observable state-holder for App-Intent-initiated navigation.
///
/// Intents write here; the UI tree reads and ultimately clears the route.
/// Using `@Observable` (not `ObservableObject`) matches the project-wide
/// tech default and works with SwiftUI's `.onChange(of:)` and `.task`
/// observation.
///
/// **Multi-window / Stage Manager semantics:**
/// - Visibility is tracked with a reference count (`visibilityCounts`) rather
///   than a plain `Set<UUID>`. This correctly handles the case where two scenes
///   (iPad Stage Manager) both show the same article: each scene calls
///   `registerVisible(_:)` on `onAppear` (+1) and `unregisterVisible(_:)` on
///   `onDisappear` (-1). The article is considered visible as long as the count
///   is > 0, so closing one window does not unregister it while the other
///   window still shows it. `visibleArticleIDs` is a computed property over
///   the non-zero keys and is passed to `shouldNavigate`.
/// - `claimNavigation()` is the atomic one-shot: first success flips
///   `navigationClaimed`. It returns `nil` until a **new** `pendingArticleRoute`
///   is assigned, `claimNavigation(forLayout:)` sees a different layout kind,
///   or `rearmNavigationClaimIfPending()` runs (container remount). Same-layout
///   callers in one run-loop turn still serialize to a single winner.
///
/// - `@MainActor` because all readers and writers are on the main actor
///   (SwiftUI views + `perform()` which hops to MainActor before writing).
/// - `nonisolated deinit {}` per the Wave invariant for `@MainActor final
///   class` — prevents SIGABRT during synchronous XCTest tearDown
///   (swiftlang/swift#87316).
@MainActor
@Observable
final class IntentRouteCenter {

    nonisolated deinit { }

    // MARK: - Singleton

    static let shared = IntentRouteCenter()

    /// Initialiser is `internal` rather than `private` so tests can
    /// create isolated instances without touching `shared`.
    init() { }

    // MARK: - Finishing

    /// A plain open is done once the UI has navigated. A translate route
    /// stays pending until `ReaderView` consumes it.
    func finishOpenRoute(_ route: ArticleRoute) {
        guard !route.translate, pendingArticleRoute == route else { return }
        pendingArticleRoute = nil
    }

    // MARK: - State

    /// Set by an intent to request navigation + optional post-navigation
    /// action. Cleared by `ReaderView` after consuming.
    var pendingArticleRoute: ArticleRoute? {
        didSet {
            // Re-arm the one-shot claim whenever a new route is assigned.
            // Setting to nil (consumer clear) also resets the flag and layout,
            // which is harmless — there is no route to claim anyway.
            navigationClaimed = false
            claimedLayout = nil
            isHeldBack = false
        }
    }

    // MARK: - Reference-counted visibility

    /// Per-article appearance count across all open scenes and stacked readers.
    ///
    /// Call `registerVisible(_:)` / `unregisterVisible(_:)` rather than
    /// mutating this directly. The dictionary is private; the public surface is
    /// the three methods below plus the computed `visibleArticleIDs` property.
    ///
    /// **Why a refcount instead of a plain Set?**
    /// When two iPad Stage Manager scenes show the *same* article, both call
    /// `registerVisible(_:)` (+1 each → count = 2). When the first scene is
    /// closed its `onDisappear` calls `unregisterVisible(_:)` (−1 → count = 1).
    /// The article stays registered until the last scene disappears.
    /// A plain `Set` would have collapsed the two inserts into one entry and
    /// then removed it on the first `onDisappear`, wrongly marking the article
    /// as no longer visible.
    ///
    /// Load-bearing assumption: app backgrounding does NOT call `onDisappear`,
    /// so counts stay accurate across background/foreground cycles —
    /// `shouldNavigate()` relies on this to skip duplicate pushes.
    private var visibilityCounts: [UUID: Int] = [:]

    /// The set of article IDs currently visible in at least one `ReaderView`
    /// across all open scenes. Computed from `visibilityCounts`; used by
    /// `shouldNavigate` to skip a redundant `NavigationPath.append` when the
    /// target article is already on screen.
    var visibleArticleIDs: Set<UUID> {
        Set(visibilityCounts.keys)
    }

    /// Increments the visibility count for `id`.
    ///
    /// Call from `ReaderView.onAppear`. Safe to call multiple times for the
    /// same `id` (each call must be balanced by a matching `unregisterVisible`).
    func registerVisible(_ id: UUID) {
        visibilityCounts[id, default: 0] += 1
    }

    /// Decrements the visibility count for `id`, removing the entry when it
    /// reaches zero. Clamped — calling with an unknown `id` or after already
    /// reaching zero is a no-op (no crash, no negative counts).
    ///
    /// Call from `ReaderView.onDisappear`.
    func unregisterVisible(_ id: UUID) {
        guard let current = visibilityCounts[id] else { return }
        if current <= 1 {
            visibilityCounts.removeValue(forKey: id)
        } else {
            visibilityCounts[id] = current - 1
        }
    }

    /// Returns `true` when `id` has a positive visibility count.
    func isVisible(_ id: UUID) -> Bool {
        (visibilityCounts[id] ?? 0) > 0
    }

    // MARK: - One-shot navigation claim

    /// Internal flag reset by `pendingArticleRoute.didSet`, a layout-kind
    /// change, or `rearmNavigationClaimIfPending()`; flipped to `true` by the
    /// first successful `claimNavigation()` call.
    private var navigationClaimed = false

    /// Last layout that successfully participated in a `claimNavigation(forLayout:)`
    /// call. `nil` until the first settled claim so a compact→regular swap
    /// after an iPhone-first claim can re-arm.
    private var claimedLayout: IntentRouteLayoutKind?

    /// The window that won the claim is still closing the Daily Digest. No
    /// shell of any window gets the route meanwhile, whatever its layout.
    private var isHeldBack = false

    /// Keeps the claimed route for its window until
    /// `rearmNavigationClaimIfPending()` runs or a new route is assigned.
    func holdBackClaimedRoute() {
        guard pendingArticleRoute != nil, navigationClaimed else { return }
        isHeldBack = true
    }

    /// Atomically claims the pending navigation route for the calling window.
    ///
    /// Returns the current `pendingArticleRoute` on the first unclaimed call,
    /// then `nil` until a new route is set, a different layout kind claims, or
    /// `rearmNavigationClaimIfPending()` runs. Not a pure one-shot for the
    /// lifetime of a pending route — see `claimNavigation(forLayout:)`.
    /// Returns `nil` immediately when no route is pending.
    ///
    /// Same-layout Stage Manager windows still serialize: the first `.onChange`
    /// handler wins. `@MainActor` makes the flag flip atomic.
    ///
    /// Note: claiming does **not** clear `pendingArticleRoute`. The route
    /// must remain in place so that the matching `ReaderView` can later
    /// consume the translate flag via `TranslateArticleIntent.consumeRoute`.
    func claimNavigation() -> ArticleRoute? {
        guard let route = pendingArticleRoute, !navigationClaimed else { return nil }
        navigationClaimed = true
        return route
    }

    /// Claims the pending route for a settled compact or regular graph.
    ///
    /// **Product rule:** at most one successful claim per layout kind (and
    /// after an explicit remount re-arm). Same layout stays one-shot so two
    /// compact windows cannot both push. A compact→regular change re-arms
    /// because that is one window rotating onto a new `NavigationPath`, not a
    /// second winner for the same graph. The rare Stage Manager case of two
    /// live scenes with different size classes can therefore claim twice;
    /// `shouldNavigate` still skips when the article is already on screen.
    func claimNavigation(forLayout layout: IntentRouteLayoutKind) -> ArticleRoute? {
        guard !isHeldBack else { return nil }
        if claimedLayout != layout {
            navigationClaimed = false
            claimedLayout = layout
        }
        return claimNavigation()
    }

    /// Re-arms the one-shot claim while a route is still pending.
    ///
    /// Call immediately before bumping `AppContainerRuntime.generation` so the
    /// remounted `ContentView` can claim again. The new tree's `NavigationPath`
    /// is empty; without a re-arm `navigationClaimed` would stay true and the
    /// intent would never push. No-op when nothing is pending.
    func rearmNavigationClaimIfPending() {
        guard pendingArticleRoute != nil else { return }
        isHeldBack = false
        navigationClaimed = false
    }

    // MARK: - Navigation guard

    /// Returns `true` when navigating to `route.articleID` would not create
    /// a duplicate: the article is not currently visible in any open scene.
    ///
    /// Extracted as a pure static helper so it can be unit-tested without
    /// a live SwiftUI hierarchy.
    static func shouldNavigate(route: ArticleRoute, visibleArticleIDs: Set<UUID>) -> Bool {
        !visibleArticleIDs.contains(route.articleID)
    }
}
