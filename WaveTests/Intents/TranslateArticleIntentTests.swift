import Testing
import Foundation
@testable import Wave

// MARK: - TranslateArticleIntentTests
//
// Boundary: these tests cover *state logic only* — ArticleRoute value
// semantics, IntentRouteCenter mutation, and the consumeRoute helper.
// SwiftUI navigation (ContentView tab switch, homePath.append, ReaderView
// showTranslation) is NOT exercised here; that path is covered by the
// Task 8 smoke test.
//
// iPad routing design note (fix for Codex P2):
// iPadContentView.handleArticleRoute does NOT switch selectedSidebarItem
// before pushing to detailPath. The detail NavigationStack registers
// .articleReaderDestination() at the stack level (not inside iPadDetailView),
// so detailPath.append(article) works from any sidebar context. Switching
// selectedSidebarItem would trigger the .onChange(of: selectedSidebarItem)
// reset that clears detailPath immediately — wiping the push before SwiftUI
// can render it. The user also stays in their current sidebar context and
// pops back to it naturally after reading. Home/Feeds/Saved/Search must not
// register a second Article destination on that same stack.
//
// iPhone routing is safe: ContentView.handleArticleRoute does switch
// selectedTab = .home before appending to homePath. This is necessary because
// iPhone uses per-tab NavigationStacks; homePath has no visible stack while
// the user is on another tab. The .onChange(of: selectedTab) in fallbackTabRoot
// only calls showTabBarIfNeeded() — it does not reset homePath — so there is
// no analogous wipe hazard on iPhone.
//
// Multi-window / Stage Manager fix:
// visibleArticleIDs is a Set<UUID> so multiple open scenes each register their
// visible ReaderView independently. claimNavigation() returns the route exactly
// once per assignment so only one window navigates per intent invocation.
@Suite(.tags(.intents))
@MainActor
struct TranslateArticleIntentTests {


    // MARK: - ArticleRoute value semantics

    @Test func articleRouteEquality() {
        let id = UUID()
        let a = ArticleRoute(articleID: id, translate: true)
        let b = ArticleRoute(articleID: id, translate: true)
        let c = ArticleRoute(articleID: id, translate: false)
        let d = ArticleRoute(articleID: UUID(), translate: true)

        #expect(a == b)
        #expect(a != c)
        #expect(a != d)
    }

    // MARK: - IntentRouteCenter state

    @Test func pendingArticleRouteDefaultsToNil() {
        let center = IntentRouteCenter()
        #expect(center.pendingArticleRoute == nil)
    }

    @Test func settingPendingArticleRoutePersists() {
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        #expect(center.pendingArticleRoute?.articleID == id)
        #expect(center.pendingArticleRoute?.translate == true)
    }

    @Test func clearingPendingArticleRouteSetsNil() {
        let center = IntentRouteCenter()
        center.pendingArticleRoute = ArticleRoute(articleID: UUID(), translate: true)
        center.pendingArticleRoute = nil
        #expect(center.pendingArticleRoute == nil)
    }

    // MARK: - TranslateArticleIntent.route helper

    @Test func routeHelperSetsExpectedRoute() {
        let center = IntentRouteCenter()
        let id = UUID()

        TranslateArticleIntent.route(articleID: id, center: center)

        #expect(center.pendingArticleRoute?.articleID == id)
        #expect(center.pendingArticleRoute?.translate == true)
    }

    @Test func routeHelperOverwritesPreviousRoute() {
        let center = IntentRouteCenter()
        let first = UUID()
        let second = UUID()

        TranslateArticleIntent.route(articleID: first, center: center)
        TranslateArticleIntent.route(articleID: second, center: center)

        #expect(center.pendingArticleRoute?.articleID == second)
    }

    // MARK: - TranslateArticleIntent.consumeRoute helper

    @Test func consumeRouteReturnsTrueAndClearsForMatchingArticle() {
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        let consumed = TranslateArticleIntent.consumeRoute(for: id, center: center)

        #expect(consumed)
        #expect(center.pendingArticleRoute == nil)
    }

    @Test func consumeRouteReturnsFalseForDifferentArticle() {
        let center = IntentRouteCenter()
        center.pendingArticleRoute = ArticleRoute(articleID: UUID(), translate: true)

        let consumed = TranslateArticleIntent.consumeRoute(for: UUID(), center: center)

        #expect(consumed == false)
        #expect(center.pendingArticleRoute != nil)
    }

    @Test func consumeRouteReturnsFalseWhenNoRoutePending() {
        let center = IntentRouteCenter()
        #expect(center.pendingArticleRoute == nil)

        let consumed = TranslateArticleIntent.consumeRoute(for: UUID(), center: center)

        #expect(consumed == false)
    }

    @Test func consumeRouteReturnsFalseWhenTranslateFlagIsFalse() {
        // A route with translate=false (future: open-only intent) must not
        // trigger the translation sheet.
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: false)

        let consumed = TranslateArticleIntent.consumeRoute(for: id, center: center)

        #expect(consumed == false)
        #expect(center.pendingArticleRoute != nil)
    }

    @Test func consumeRouteFiresOnlyOnce() {
        // Simulates ReaderView calling consumeRoute twice (e.g. onAppear + onChange).
        // Only the first call should succeed.
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        let first = TranslateArticleIntent.consumeRoute(for: id, center: center)
        let second = TranslateArticleIntent.consumeRoute(for: id, center: center)

        #expect(first)
        #expect(second == false)
    }

    // MARK: - IntentRouteCenter visibility (reference-counted)

    @Test func visibleArticleIDsDefaultsToEmpty() {
        let center = IntentRouteCenter()
        #expect(center.visibleArticleIDs.isEmpty)
    }

    @Test func registerMakesArticleVisible() {
        let center = IntentRouteCenter()
        let id = UUID()

        center.registerVisible(id)

        #expect(center.visibleArticleIDs.contains(id))
        #expect(center.isVisible(id))
    }

    @Test func registerThenUnregisterRemovesArticle() {
        let center = IntentRouteCenter()
        let id = UUID()

        center.registerVisible(id)
        center.unregisterVisible(id)

        #expect(center.visibleArticleIDs.contains(id) == false)
        #expect(center.isVisible(id) == false)
    }

    @Test func unregisterUnknownIdIsNoop() {
        // Unregistering an ID that was never registered must not crash or
        // corrupt state (e.g. unexpected onDisappear call).
        let center = IntentRouteCenter()
        let id = UUID()

        center.unregisterVisible(id) // must not crash

        #expect(center.visibleArticleIDs.isEmpty)
        #expect(center.isVisible(id) == false)
    }

    @Test func refcountTwoRegistersOneUnregisterStaysVisible() {
        // Two scenes both showing the same article — first scene closes, second
        // still shows it. The article must stay visible after the first unregister.
        let center = IntentRouteCenter()
        let id = UUID()

        center.registerVisible(id)
        center.registerVisible(id)

        center.unregisterVisible(id) // scene 1 closes

        #expect(center.isVisible(id))
        #expect(center.visibleArticleIDs.contains(id))
    }

    @Test func refcountTwoRegistersAndTwoUnregistersRemovesArticle() {
        // Both scenes close — article must no longer be visible.
        let center = IntentRouteCenter()
        let id = UUID()

        center.registerVisible(id)
        center.registerVisible(id)

        center.unregisterVisible(id)
        center.unregisterVisible(id)

        #expect(center.isVisible(id) == false)
        #expect(center.visibleArticleIDs.contains(id) == false)
    }

    @Test func refcountDoesNotGoNegative() {
        // Extra unregister calls after count reaches zero must be safe.
        let center = IntentRouteCenter()
        let id = UUID()

        center.registerVisible(id)
        center.unregisterVisible(id)
        center.unregisterVisible(id) // surplus call — must not crash or produce negative count

        #expect(center.isVisible(id) == false)
        #expect(center.visibleArticleIDs.isEmpty)
    }

    @Test func stackedReaderScenario() {
        // Simulate: ReaderView A appears (bottom of stack), then B is pushed.
        // Popping B (unregister B) → A must STILL be visible.
        let center = IntentRouteCenter()
        let idA = UUID()
        let idB = UUID()

        // A appears (bottom of stack)
        center.registerVisible(idA)
        // B pushed on top of A
        center.registerVisible(idB)

        #expect(center.isVisible(idA))
        #expect(center.isVisible(idB))

        // B is popped
        center.unregisterVisible(idB)

        #expect(center.isVisible(idA))
        #expect(center.isVisible(idB) == false)
    }

    // MARK: - IntentRouteCenter.shouldNavigate (set-based)

    @Test func shouldNavigateReturnsTrueWhenNoArticleVisible() {
        // No visible article — navigation should proceed.
        let route = ArticleRoute(articleID: UUID(), translate: true)
        #expect(IntentRouteCenter.shouldNavigate(route: route, visibleArticleIDs: []))
    }

    @Test func shouldNavigateReturnsTrueWhenDifferentArticleVisible() {
        // A different article is visible — still navigate to the new one.
        let routeID = UUID()
        let route = ArticleRoute(articleID: routeID, translate: true)
        #expect(IntentRouteCenter.shouldNavigate(route: route, visibleArticleIDs: [UUID()]))
    }

    @Test func shouldNavigateReturnsFalseWhenSameArticleAlreadyVisible() {
        // The exact same article is already on screen — skip the push.
        let id = UUID()
        let route = ArticleRoute(articleID: id, translate: true)
        #expect(IntentRouteCenter.shouldNavigate(route: route, visibleArticleIDs: [id]) == false)
    }

    @Test func shouldNavigateReturnsFalseWhenArticleVisibleAmongSeveral() {
        // Target article visible in one of several open readers (Stage Manager).
        let targetID = UUID()
        let otherIDs: Set<UUID> = [UUID(), targetID, UUID()]
        let route = ArticleRoute(articleID: targetID, translate: true)
        #expect(IntentRouteCenter.shouldNavigate(route: route, visibleArticleIDs: otherIDs) == false)
    }

    // MARK: - claimNavigation (one-shot)

    @Test func claimNavigationReturnsNilWhenNoRoute() {
        let center = IntentRouteCenter()
        #expect(center.claimNavigation() == nil)
    }

    @Test func claimNavigationReturnsRouteOnFirstCallThenNil() {
        // Simulates two windows both observing pendingArticleRoute and calling
        // claimNavigation — only the first should get the route.
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        let first = center.claimNavigation()
        let second = center.claimNavigation()

        #expect(first?.articleID == id)
        #expect(second == nil)
    }

    @Test func claimNavigationDoesNotClearPendingRoute() {
        // claimNavigation is intentionally non-destructive: pendingArticleRoute
        // must remain so that the matching ReaderView can consume the translate flag.
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        _ = center.claimNavigation()

        #expect(center.pendingArticleRoute != nil)
        #expect(center.pendingArticleRoute?.articleID == id)
    }

    @Test func claimNavigationReArmedAfterNewRouteAssigned() {
        // Re-setting pendingArticleRoute must re-arm the one-shot claim.
        let center = IntentRouteCenter()
        let first = UUID()
        let second = UUID()

        center.pendingArticleRoute = ArticleRoute(articleID: first, translate: true)
        _ = center.claimNavigation() // claim first route

        // Set a new route — claim must be available again.
        center.pendingArticleRoute = ArticleRoute(articleID: second, translate: true)

        let claimed = center.claimNavigation()
        #expect(claimed?.articleID == second)
    }

    @Test func claimNavigationReArmedAfterRouteClearedThenReSet() {
        // Consumer clears route to nil, then a new intent fires — claim must work.
        let center = IntentRouteCenter()
        let id = UUID()

        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)
        _ = center.claimNavigation()

        // Consumer clears (ReaderView sets pendingArticleRoute = nil)
        center.pendingArticleRoute = nil

        // New intent fires
        let newID = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: newID, translate: true)
        let claimed = center.claimNavigation()

        #expect(claimed?.articleID == newID)
    }
}
