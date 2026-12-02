import Testing
import Foundation
@testable import Wave

/// Layout-kind and remount re-arm for `IntentRouteCenter` (B-013).
/// One-shot claim without a layout is covered in `TranslateArticleIntentTests`.
@Suite(.tags(.intents))
@MainActor
struct IntentRouteCenterClaimTests {

    @Test func claimNavigationForLayoutIsOneShotForTheSameLayout() {
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        let first = center.claimNavigation(forLayout: .compact)
        let second = center.claimNavigation(forLayout: .compact)

        #expect(first?.articleID == id)
        #expect(second == nil)
    }

    @Test func claimNavigationForLayoutRearmsWhenLayoutKindChanges() {
        // Chosen product rule (B-013 P2): at most one claim per layout kind.
        // Compact then regular on the *same* center is one window rotating,
        // not two compact Stage Manager windows (those stay one-shot).
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        #expect(center.claimNavigation(forLayout: .compact)?.articleID == id)
        #expect(center.claimNavigation(forLayout: .compact) == nil)

        let afterRotation = center.claimNavigation(forLayout: .regular)
        #expect(afterRotation?.articleID == id)
        #expect(center.pendingArticleRoute?.articleID == id)
    }

    @Test func rearmNavigationClaimIfPendingAllowsASecondClaim() {
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        #expect(center.claimNavigation(forLayout: .compact)?.articleID == id)
        center.rearmNavigationClaimIfPending()

        #expect(center.claimNavigation(forLayout: .compact)?.articleID == id)
    }

    @Test func rearmNavigationClaimIfPendingIsNoOpWithoutARoute() {
        let center = IntentRouteCenter()
        center.rearmNavigationClaimIfPending()
        #expect(center.claimNavigation() == nil)
        #expect(center.pendingArticleRoute == nil)
    }

    // MARK: - F-015 Slice 1: rapid pose flips + visibility during graph swap

    @Test func rapidCompactRegularCompactFlipRearmsPendingRouteEachTime() {
        let center = IntentRouteCenter()
        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)

        #expect(center.claimNavigation(forLayout: .compact)?.articleID == id)
        #expect(center.claimNavigation(forLayout: .compact) == nil)

        #expect(center.claimNavigation(forLayout: .regular)?.articleID == id)
        #expect(center.claimNavigation(forLayout: .regular) == nil)

        #expect(center.claimNavigation(forLayout: .compact)?.articleID == id)
        #expect(center.pendingArticleRoute?.articleID == id)
    }

    @Test func visibilityRefcountSurvivesOverlappingGraphSwapUnregisterOrder() {
        // Compact and Regular graphs can overlap briefly; do not assume
        // onDisappear runs before onAppear. Refcount must stay ≥ 1 while
        // either graph still shows the article.
        let center = IntentRouteCenter()
        let id = UUID()

        center.registerVisible(id) // compact Reader
        center.registerVisible(id) // regular detail appears first
        #expect(center.isVisible(id))

        center.unregisterVisible(id) // compact tears down
        #expect(center.isVisible(id))

        center.unregisterVisible(id) // regular tears down
        #expect(center.isVisible(id) == false)
    }

    @Test func visibilityRefcountHandlesAppearAfterDisappearDuringSwap() {
        let center = IntentRouteCenter()
        let id = UUID()

        center.registerVisible(id)
        center.unregisterVisible(id) // old graph gone first
        #expect(center.isVisible(id) == false)

        center.registerVisible(id) // new graph appears
        #expect(center.isVisible(id))
    }
}
