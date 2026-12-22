import Testing
import SwiftUI
@testable import Wave

/// B-039: iPad reader alone on screen had no way back to the article list.
struct IPadColumnOverlayPolicyTests {
    @Test func columnsFloatWhenTheReaderIsAsWideAsTheSplitView() {
        // Portrait: the reader keeps the full width, the list floats above.
        #expect(IPadColumnOverlayPolicy.columnsOverlayDetail(detailWidth: 820, containerWidth: 820))
        #expect(IPadColumnOverlayPolicy.columnsOverlayDetail(detailWidth: 819.5, containerWidth: 820))
    }

    @Test func columnsSitBesideANarrowerReader() {
        // Landscape: sidebar and list take their share of the width.
        #expect(!IPadColumnOverlayPolicy.columnsOverlayDetail(detailWidth: 520, containerWidth: 1180))
    }

    @Test func unmeasuredLayoutIsNotTreatedAsFloating() {
        #expect(!IPadColumnOverlayPolicy.columnsOverlayDetail(detailWidth: 0, containerWidth: 0))
    }

    @Test func pickingAnArticleUnderAFloatingListShowsTheReader() {
        #expect(
            IPadColumnOverlayPolicy.visibilityAfterSelectingArticle(current: .all, columnsOverlayDetail: true)
                == .detailOnly
        )
        #expect(
            IPadColumnOverlayPolicy.visibilityAfterSelectingArticle(current: .doubleColumn, columnsOverlayDetail: true)
                == .detailOnly
        )
    }

    @Test func pickingAnArticleBesideTheListKeepsTheColumns() {
        #expect(
            IPadColumnOverlayPolicy.visibilityAfterSelectingArticle(current: .all, columnsOverlayDetail: false)
                == .all
        )
    }

    @Test func readerAloneOnScreenOffersTheWayBackToTheList() {
        #expect(IPadColumnOverlayPolicy.readerNeedsListReveal(.detailOnly))
        #expect(!IPadColumnOverlayPolicy.readerNeedsListReveal(.all))
        #expect(!IPadColumnOverlayPolicy.readerNeedsListReveal(.doubleColumn))
        // `.automatic` is left out on purpose: SwiftUI's `==` for it is not
        // a plain value comparison, and the split view never reports it once
        // it has laid out.
    }

    // MARK: - Presentation model (review of PR #108)

    @MainActor
    private func floatingColumns() -> IPadColumnPresentation {
        let columns = IPadColumnPresentation()
        columns.splitWidth = 820
        columns.detailWidth = 820
        return columns
    }

    @MainActor
    @Test func pickingTheSameArticleAgainShowsTheReaderAgain() {
        let columns = floatingColumns()
        let selection = IPadArticleSelectionModel()
        let article = UUID()

        selection.pickFromList(article)
        columns.articlePickedFromList()
        #expect(columns.columnVisibility == .detailOnly)
        #expect(columns.readerNeedsListReveal)

        columns.revealList()
        #expect(columns.columnVisibility == .doubleColumn)
        #expect(!columns.readerNeedsListReveal)

        // Same ID: the selection does not change, the pick still counts.
        let picksBefore = selection.listPicks
        selection.pickFromList(article)
        columns.articlePickedFromList()
        #expect(selection.selectedArticleID == article)
        #expect(selection.listPicks == picksBefore + 1)
        #expect(columns.columnVisibility == .detailOnly)
    }

    @MainActor
    @Test func programmaticRoutesAreNotListPicks() {
        let selection = IPadArticleSelectionModel()
        let insights = IPadReadingInsightsPresentation()

        selection.select(UUID())
        IPadThreeColumnArticleRoute.accept(articleID: UUID(), selection: selection, readingInsights: insights)

        // Nothing for the pick observer to react to: an intent leaves the
        // columns alone, whatever width was measured last.
        #expect(selection.listPicks == 0)
    }

    @MainActor
    @Test func pickBesideTheListKeepsAllColumns() {
        let columns = IPadColumnPresentation()
        columns.splitWidth = 1180
        columns.detailWidth = 520

        columns.articlePickedFromList()

        #expect(columns.columnVisibility == .all)
    }

    // MARK: - Too narrow for three columns (iOS 18, B-106)

    @MainActor
    private func fit(_ columns: IPadColumnPresentation, width: CGFloat) {
        columns.fitSidebar(containerWidth: width, sidebarWidth: 280, listWidth: 420)
    }

    /// iPad Pro 11: 834 pt upright leave the reader 134 pt, 1194 pt leave 494.
    @Test func readerNeedsTheWidthOfASmallPhone() {
        func fits(_ width: CGFloat) -> Bool {
            IPadColumnOverlayPolicy.readerFitsBesideAllColumns(containerWidth: width, sidebarWidth: 280, listWidth: 420)
        }
        #expect(!fits(834))
        #expect(!fits(1019))
        #expect(fits(1020))
        #expect(fits(1194))
        #expect(fits(0), "Not measured yet")
    }

    @MainActor
    @Test func sidebarGivesWayWhenTheReaderHasNoRoom() {
        let columns = IPadColumnPresentation()
        fit(columns, width: 1194)
        #expect(columns.columnVisibility == .all)

        fit(columns, width: 834)
        #expect(columns.columnVisibility == .doubleColumn)
    }

    @MainActor
    @Test func sidebarOpenedUprightGivesWayToTheNextArticle() {
        let columns = IPadColumnPresentation()
        fit(columns, width: 834)
        columns.columnVisibility = .all

        fit(columns, width: 834)
        #expect(columns.columnVisibility == .doubleColumn)
    }

    /// Wave never opens a column here: whoever closed the sidebar last wins.
    @MainActor
    @Test func fittingNeverOpensAColumn() {
        for visibility in [NavigationSplitViewVisibility.doubleColumn, .detailOnly] {
            let columns = IPadColumnPresentation()
            fit(columns, width: 834)
            columns.columnVisibility = .all
            columns.columnVisibility = visibility
            fit(columns, width: 834)
            #expect(columns.columnVisibility == visibility)
            fit(columns, width: 1194)
            #expect(columns.columnVisibility == visibility)
        }
    }

    @MainActor
    @Test func unknownWidthChangesNothing() {
        let columns = IPadColumnPresentation()
        fit(columns, width: 0)
        #expect(columns.columnVisibility == .all)
    }
}
