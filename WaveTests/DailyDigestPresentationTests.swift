import Foundation
import Testing
@testable import Wave

/// An article an intent asks for must end up on screen while the Daily Digest
/// is open, also when the Duo is folded in between (B-100).
@MainActor
struct DailyDigestPresentationTests {
    private let digest = DailyDigestPresentation()
    private let center = IntentRouteCenter()
    private let target = UUID()

    private func request(_ articleID: UUID? = nil, translate: Bool = false) -> ArticleRoute {
        let route = ArticleRoute(articleID: articleID ?? target, translate: translate)
        center.pendingArticleRoute = route
        return route
    }

    private func openDigest() {
        digest.isPresented = true
        digest.didAppear()
    }

    /// What both shells do with a claimed route. `true` means: navigate now.
    private func claimAndNavigate(_ layout: IntentRouteLayoutKind, covered: UUID? = nil) -> Bool {
        guard let route = center.claimNavigation(forLayout: layout) else { return false }
        return !digest.holdsBack(route, in: center, coveredArticleID: covered)
    }

    @Test(arguments: [IntentRouteLayoutKind.compact, .regular])
    func digestClosesFirstThenTheRouteIsClaimedAgain(_ layout: IntentRouteLayoutKind) {
        openDigest()
        let route = request()

        #expect(!claimAndNavigate(layout))
        #expect(!digest.isPresented)
        #expect(center.pendingArticleRoute == route)

        digest.didDismiss(routeCenter: center)
        #expect(digest.dismissalCount == 1)
        #expect(claimAndNavigate(layout))
    }

    @Test func foldWhileTheDigestClosesStillWaitsForTheDismissal() {
        openDigest()
        let route = request(translate: true)
        #expect(!claimAndNavigate(.compact))

        // The split mounts while the cover is still animating away, and the
        // Duo may even be folded back before it is gone.
        #expect(!claimAndNavigate(.regular))
        #expect(!claimAndNavigate(.compact))
        #expect(center.pendingArticleRoute == route)

        digest.didDismiss(routeCenter: center)
        #expect(claimAndNavigate(.regular))
        #expect(!claimAndNavigate(.regular))
    }

    @Test func newerRouteDuringTheClosingReplacesTheWaitingOne() {
        openDigest()
        _ = request()
        #expect(!claimAndNavigate(.compact))

        let newer = request(UUID())
        #expect(!claimAndNavigate(.compact))

        digest.didDismiss(routeCenter: center)
        #expect(center.pendingArticleRoute == newer)
        #expect(claimAndNavigate(.compact))
    }

    @Test func routeArrivingWhileTheUserClosesTheDigestWaits() {
        openDigest()
        digest.isPresented = false
        // Even for the article the closing digest still shows.
        center.registerVisible(target)
        _ = request()
        #expect(!claimAndNavigate(.compact))

        center.unregisterVisible(target)
        digest.didDismiss(routeCenter: center)
        #expect(claimAndNavigate(.compact))
    }

    /// Two windows on the iPad, with the same or a different width class.
    @Test(arguments: [IntentRouteLayoutKind.compact, .regular])
    func anotherWindowCannotTakeTheRouteWhileTheDigestCloses(_ otherWindow: IntentRouteLayoutKind) {
        openDigest()
        _ = request()
        #expect(!claimAndNavigate(.compact))
        #expect(center.claimNavigation(forLayout: otherWindow) == nil)

        digest.didDismiss(routeCenter: center)
        #expect(claimAndNavigate(.compact))
    }

    @Test func containerReloadReleasesAHeldRoute() {
        openDigest()
        let route = request()
        #expect(!claimAndNavigate(.compact))

        // The window is rebuilt and its digest never reports a dismissal.
        center.rearmNavigationClaimIfPending()
        #expect(center.claimNavigation(forLayout: .compact) == route)
    }

    @Test func articleAlreadyOpenInTheDigestKeepsItOpen() {
        openDigest()
        center.registerVisible(target)
        _ = request(translate: true)
        #expect(claimAndNavigate(.compact))
        #expect(digest.isPresented)
    }

    @Test func articleOpenBeneathTheDigestIsUncovered() {
        openDigest()
        center.registerVisible(target)
        _ = request()
        #expect(!claimAndNavigate(.regular, covered: target))
        #expect(!digest.isPresented)
    }

    @Test func digestThatNeverAppearedDoesNotBlockTheRoute() {
        digest.isPresented = true
        _ = request()
        #expect(claimAndNavigate(.compact))
        #expect(!digest.isPresented)
    }

    @Test func closingByHandLeavesAnAlreadyClaimedRouteAlone() {
        _ = request(translate: true)
        #expect(claimAndNavigate(.compact))
        openDigest()
        digest.isPresented = false
        digest.didDismiss(routeCenter: center)
        #expect(!claimAndNavigate(.compact))
    }
}
