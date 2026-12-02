import Testing
import Foundation
import SwiftUI
@testable import Wave

@MainActor
struct DuoLayoutSupportTests {

    @Test func shouldClearPathsIgnoresNilToSettledFirstFrame() {
        #expect(CompactNavigationReset.shouldClearPaths(
            from: AppShellSnapshot(horizontalSizeClass: nil),
            to: AppShellSnapshot(horizontalSizeClass: .compact)
        ) == false)
        #expect(CompactNavigationReset.shouldClearPaths(
            from: AppShellSnapshot(horizontalSizeClass: nil, idiom: .pad),
            to: AppShellSnapshot(horizontalSizeClass: .regular, idiom: .pad)
        ) == false)
    }

    @Test func shouldClearPathsWhenCrossingCompactBoundary() {
        #expect(CompactNavigationReset.shouldClearPaths(
            from: AppShellSnapshot(horizontalSizeClass: .compact, idiom: .pad),
            to: AppShellSnapshot(horizontalSizeClass: .regular, idiom: .pad)
        ))
        #expect(CompactNavigationReset.shouldClearPaths(
            from: AppShellSnapshot(horizontalSizeClass: .regular, idiom: .pad),
            to: AppShellSnapshot(horizontalSizeClass: .compact, idiom: .pad)
        ))
    }

    @Test func phoneBookAndCoverStayOnThePhoneShell() {
        let book = AppShellSnapshot(horizontalSizeClass: .regular, isLandscape: false, idiom: .phone, hinge: .fullyOpen)
        let cover = AppShellSnapshot(horizontalSizeClass: .compact, isLandscape: false, idiom: .phone, hinge: .closed)
        let coverLandscape = AppShellSnapshot(horizontalSizeClass: .regular, isLandscape: true, idiom: .phone, hinge: .closed)
        #expect(AppShellPolicy.usesPhoneTabs(book))
        #expect(AppShellPolicy.usesPhoneTabs(cover))
        #expect(AppShellPolicy.usesPhoneTabs(coverLandscape))
        #expect(AppShellPolicy.usesPadSplit(book) == false)
        #expect(CompactNavigationReset.shouldClearPaths(from: cover, to: book) == false)
    }

    @Test func widescreenOpenUsesThePadSplit() {
        let book = AppShellSnapshot(horizontalSizeClass: .regular, isLandscape: false, idiom: .phone, hinge: .fullyOpen)
        let widescreen = AppShellSnapshot(horizontalSizeClass: .regular, isLandscape: true, idiom: .phone, hinge: .fullyOpen)
        #expect(AppShellPolicy.usesPadSplit(widescreen))
        #expect(AppShellPolicy.usesPhoneTabs(widescreen) == false)
        #expect(CompactNavigationReset.shouldClearPaths(from: book, to: widescreen))
    }

    @Test func tentHasNoSplitShell() {
        let tent = AppShellSnapshot(horizontalSizeClass: .regular, isLandscape: true, idiom: .phone, hinge: .partial)
        #expect(AppShellPolicy.usesPhoneTabs(tent))
        #expect(AppShellPolicy.usesPadSplit(tent) == false)
    }

    @Test func phoneWithoutAHingeStaysOnTabsInLandscape() {
        let maxLandscape = AppShellSnapshot(horizontalSizeClass: .regular, isLandscape: true, idiom: .phone, hinge: .unavailable)
        #expect(AppShellPolicy.usesPhoneTabs(maxLandscape))
        #expect(AppShellPolicy.usesPadSplit(maxLandscape) == false)
    }

    @Test func regularPadUsesTheSplitShell() {
        let pad = AppShellSnapshot(horizontalSizeClass: .regular, idiom: .pad)
        #expect(AppShellPolicy.usesPadSplit(pad))
        #expect(AppShellPolicy.usesPhoneTabs(pad) == false)
        #expect(AppShellPolicy.usesPhoneTabs(AppShellSnapshot(horizontalSizeClass: .compact, idiom: .pad)))
        #expect(AppShellPolicy.usesPhoneTabs(AppShellSnapshot(horizontalSizeClass: nil, idiom: .phone)) == false)
    }

    @Test func shouldClearPathsIgnoresSameClassAndNilNil() {
        #expect(CompactNavigationReset.shouldClearPaths(
            from: AppShellSnapshot(horizontalSizeClass: .compact),
            to: AppShellSnapshot(horizontalSizeClass: .compact)
        ) == false)
        #expect(CompactNavigationReset.shouldClearPaths(
            from: AppShellSnapshot(horizontalSizeClass: .regular, idiom: .pad),
            to: AppShellSnapshot(horizontalSizeClass: .regular, idiom: .pad)
        ) == false)
        #expect(CompactNavigationReset.shouldClearPaths(
            from: AppShellSnapshot(horizontalSizeClass: nil),
            to: AppShellSnapshot(horizontalSizeClass: nil)
        ) == false)
    }

    @Test func continuityStoreArmsAndConsumesTheOpenReader() {
        let store = LayoutContinuityStore()
        let id = UUID()

        _ = store.readerAppeared(id)
        #expect(store.openArticleID == id)

        store.armRestoreFromOpenReader()
        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == id)
        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == nil)
        #expect(store.openArticleID == id)
    }

    @Test func continuityStoreArmWithoutOpenYieldsNil() {
        let store = LayoutContinuityStore()
        store.armRestoreFromOpenReader()
        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == nil)
        #expect(LayoutContinuityPolicy.shouldRestoreReader(pendingArticleID: nil) == false)
    }

    @Test func twoScenesDoNotCrossRestore() {
        let windowA = LayoutContinuityStore()
        let windowB = LayoutContinuityStore()
        let articleA = UUID()
        let articleB = UUID()

        _ = windowA.readerAppeared(articleA)
        _ = windowB.readerAppeared(articleB)
        windowA.armRestoreFromOpenReader()
        windowB.armRestoreFromOpenReader()

        #expect(LayoutContinuityHandoff.restoredArticleID(from: windowA) == articleA)
        #expect(LayoutContinuityHandoff.restoredArticleID(from: windowB) == articleB)
        #expect(LayoutContinuityHandoff.restoredArticleID(from: windowA) == nil)
        #expect(LayoutContinuityHandoff.restoredArticleID(from: windowB) == nil)
    }

    @Test func failedRestoreDoesNotRetryOnTheNextMount() {
        let store = LayoutContinuityStore()
        let missingArticle = UUID()
        _ = store.readerAppeared(missingArticle)
        store.armRestoreFromOpenReader()

        let pending = LayoutContinuityHandoff.restoredArticleID(from: store)
        #expect(pending == missingArticle)
        // The shell consumes once, then fails to fetch. A later mount must not retry.
        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == nil)
    }

    // MARK: - B-044: closed reader and current section across a fold

    @Test func closedReaderIsNotRestoredAfterTheNextFold() async {
        let store = LayoutContinuityStore()
        let token = store.readerAppeared(UUID())
        await store.readerDisappeared(token).value

        store.armRestoreFromOpenReader()

        #expect(store.openArticleID == nil)
        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == nil)
    }

    /// A shell swap removes the old reader in the same update that arms the
    /// restore. If SwiftUI reports the disappearance first, the arming must
    /// still see the reader.
    @Test func swapRestoresTheReaderWhenItsDisappearanceIsReportedFirst() async {
        let store = LayoutContinuityStore()
        let article = UUID()
        let token = store.readerAppeared(article)

        let signOff = store.readerDisappeared(token)
        store.armRestoreFromOpenReader()

        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == article)
        await signOff.value
        #expect(store.openArticleID == nil)
    }

    @Test func swapRestoresTheReaderWhenTheArmingRunsFirst() async {
        let store = LayoutContinuityStore()
        let article = UUID()
        let token = store.readerAppeared(article)

        store.armRestoreFromOpenReader()
        await store.readerDisappeared(token).value

        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == article)
    }

    /// The old shell's reader may sign off after the new shell's reader for
    /// the same article has registered. That must not drop the new one.
    @Test func lateSignOffOfTheOldReaderKeepsTheRestoredOne() async {
        let store = LayoutContinuityStore()
        let article = UUID()
        let oldToken = store.readerAppeared(article)
        store.armRestoreFromOpenReader()
        _ = LayoutContinuityHandoff.restoredArticleID(from: store)

        _ = store.readerAppeared(article)
        await store.readerDisappeared(oldToken).value

        #expect(store.openArticleID == article)
    }

    /// An intent can push article B over an open reader A. Closing B leaves A.
    @Test func closingAPushedReaderLeavesTheOneBeneath() async {
        let store = LayoutContinuityStore()
        let beneath = UUID()
        _ = store.readerAppeared(beneath)
        let pushed = store.readerAppeared(UUID())

        await store.readerDisappeared(pushed).value
        store.armRestoreFromOpenReader()

        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == beneath)
    }

    /// A covered reader may be told it disappeared and come back with a new
    /// token when the pushed one is popped, in either order.
    @Test func coveredReaderReturnsWithANewTokenAfterThePushedOneCloses() async {
        for reappearsFirst in [true, false] {
            let store = LayoutContinuityStore()
            let beneath = UUID()
            let firstToken = store.readerAppeared(beneath)
            let pushed = store.readerAppeared(UUID())
            let lateSignOff = store.readerDisappeared(firstToken)

            let secondToken: Int
            if reappearsFirst {
                secondToken = store.readerAppeared(beneath)
                await store.readerDisappeared(pushed).value
            } else {
                await store.readerDisappeared(pushed).value
                secondToken = store.readerAppeared(beneath)
            }
            await lateSignOff.value

            #expect(store.openArticleID == beneath)
            await store.readerDisappeared(secondToken).value
            #expect(store.openArticleID == nil)
        }
    }

    @Test func reopeningAfterACloseRestoresTheNewArticle() async {
        let store = LayoutContinuityStore()
        let second = UUID()
        let first = store.readerAppeared(UUID())
        await store.readerDisappeared(first).value
        _ = store.readerAppeared(second)

        store.armRestoreFromOpenReader()

        #expect(LayoutContinuityHandoff.restoredArticleID(from: store) == second)
    }

    @Test func sectionSurvivesTheFoldInBothDirections() {
        let store = LayoutContinuityStore()
        #expect(store.lastSection == .home)

        store.noteSection(.feeds)
        #expect(LayoutContinuityPolicy.sidebarItem(forCompactTab: store.lastSection) == .feeds)

        store.noteSection(LayoutContinuityPolicy.compactTab(forSidebar: .settings))
        #expect(store.lastSection == .settings)
    }

    @Test func sidebarItemsMapToTheirCompactTab() {
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: .home) == .home)
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: .feeds) == .feeds)
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: .feed(UUID())) == .feeds)
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: .folder(UUID())) == .feeds)
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: .saved) == .saved)
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: .settings) == .settings)
        // No search tab in the iOS 18 fallback bar: an empty screen is worse than Home.
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: .search) == .home)
        #expect(LayoutContinuityPolicy.compactTab(forSidebar: nil) == .home)
    }

    @Test func compactTabsMapToTheirSidebarItem() {
        for tab in AppTab.allCases {
            let item = LayoutContinuityPolicy.sidebarItem(forCompactTab: tab)
            if tab != .search {
                #expect(LayoutContinuityPolicy.compactTab(forSidebar: item) == tab)
            }
        }
        #expect(LayoutContinuityPolicy.sidebarItem(forCompactTab: .search) == .search)
    }

    @Test func readerFirstPrefersHomeContexts() {
        #expect(LayoutContinuityPolicy.preferredCompactTab == .home)
        #expect(LayoutContinuityPolicy.preferredRegularSidebar == .home)
    }

    @Test func reservedLayoutIsInactiveWithoutFrames() {
        let result = ReservedRegionLayout.evaluate(
            container: CGRect(x: 0, y: 0, width: 400, height: 800),
            regions: []
        )
        #expect(result == .inactive)
    }

    @Test func reservedLayoutPadsALeadingOcclusionStrip() {
        let container = CGRect(x: 0, y: 0, width: 400, height: 800)
        let fold = DuoReservedRegion(
            frame: CGRect(x: 0, y: 0, width: 24, height: 800),
            isActive: true,
            kind: .occlusion
        )
        let result = ReservedRegionLayout.evaluate(container: container, regions: [fold])
        #expect(result.clearance.leading == 24)
        #expect(result.clearance.trailing == 0)
        #expect(result.splitsAroundDivision == false)
    }

    @Test func reservedLayoutPadsATrailingCameraThatReachesTheEdge() {
        let container = CGRect(x: 0, y: 0, width: 400, height: 800)
        let camera = DuoReservedRegion(
            frame: CGRect(x: 360, y: 100, width: 40, height: 40),
            isActive: true,
            kind: .occlusion
        )
        let result = ReservedRegionLayout.evaluate(container: container, regions: [camera])
        #expect(result.clearance.trailing == 40)
        #expect(result.clearance.leading == 0)
        #expect(result.clearance.top == 0)
        #expect(result.splitsAroundDivision == false)
    }

    @Test func reservedLayoutIgnoresInactiveAndNonIntersectingFrames() {
        let container = CGRect(x: 0, y: 0, width: 400, height: 800)
        let outside = DuoReservedRegion(
            frame: CGRect(x: 500, y: 0, width: 40, height: 40),
            isActive: true,
            kind: .occlusion
        )
        let inactive = DuoReservedRegion(
            frame: CGRect(x: 0, y: 0, width: 24, height: 800),
            isActive: false,
            kind: .occlusion
        )
        let result = ReservedRegionLayout.evaluate(container: container, regions: [outside, inactive])
        #expect(result == .inactive)
    }

    @Test func reservedLayoutSplitsAroundAnInteriorDivisionWithoutEdgeInsets() {
        let container = CGRect(x: 0, y: 0, width: 400, height: 80)
        let hinge = DuoReservedRegion(
            frame: CGRect(x: 190, y: -20, width: 20, height: 840),
            isActive: true,
            kind: .division
        )
        let result = ReservedRegionLayout.evaluate(container: container, regions: [hinge])
        #expect(result.clearance == EdgeInsets())
        #expect(result.splitsAroundDivision)
    }

    @Test func reservedLayoutDoesNotSplitAnInteriorOcclusion() {
        let container = CGRect(x: 0, y: 0, width: 400, height: 80)
        let camera = DuoReservedRegion(
            frame: CGRect(x: 190, y: -20, width: 20, height: 840),
            isActive: true,
            kind: .occlusion
        )
        let result = ReservedRegionLayout.evaluate(container: container, regions: [camera])
        #expect(result == .inactive)
    }
}
