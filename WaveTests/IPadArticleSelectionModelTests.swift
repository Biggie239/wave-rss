import Testing
import Foundation
@testable import Wave

@MainActor
struct IPadArticleSelectionModelTests {

    @Test func selectAndClearUpdateSelectedArticleID() {
        let model = IPadArticleSelectionModel()
        let id = UUID()

        #expect(model.selectedArticleID == nil)

        model.select(id)
        #expect(model.selectedArticleID == id)

        model.clear()
        #expect(model.selectedArticleID == nil)
    }

    @Test func selectReplacesPreviousSelection() {
        let model = IPadArticleSelectionModel()
        let first = UUID()
        let second = UUID()

        model.select(first)
        model.select(second)

        #expect(model.selectedArticleID == second)
    }
}

@MainActor
struct IPadDetailColumnPolicyTests {

    @Test func utilitySidebarHidesReaderWithoutSelection() {
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: .settings, selectedArticleID: nil) == .settings)
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: .feeds, selectedArticleID: nil) == .empty)
        #expect(IPadDetailColumnPolicy.showsArticleListContext(.settings) == false)
        #expect(IPadDetailColumnPolicy.showsArticleListContext(.feeds) == false)
    }

    @Test func selectionShowsReaderEvenWhenSidebarIsFeedsOrSettings() {
        let id = UUID()
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: .settings, selectedArticleID: id) == .reader)
        #expect(IPadDetailColumnPolicy.showsArticleListContext(.feeds) == false)
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: .feeds, selectedArticleID: id) == .reader)
    }

    @Test func articleContextsShowReaderOrPlaceholder() {
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: .home, selectedArticleID: nil) == .reader)
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: .saved, selectedArticleID: nil) == .reader)
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: .search, selectedArticleID: nil) == .reader)
        #expect(IPadDetailColumnPolicy.showsArticleListContext(.home) == true)
        #expect(IPadDetailColumnPolicy.showsArticleListContext(.feed(UUID())) == true)
        #expect(IPadDetailColumnPolicy.showsArticleListContext(.folder(UUID())) == true)
    }

    @Test func nilSidebarStillShowsArticleListContext() {
        #expect(IPadDetailColumnPolicy.showsArticleListContext(nil) == true)
        #expect(IPadDetailColumnPolicy.detailContent(sidebar: nil, selectedArticleID: nil) == .reader)
    }

    @Test func readingInsightsYieldsToArticleSelection() {
        let id = UUID()
        #expect(
            IPadDetailColumnPolicy.detailContent(
                sidebar: .home,
                selectedArticleID: nil,
                showsReadingInsights: true
            ) == .readingInsights
        )
        #expect(
            IPadDetailColumnPolicy.detailContent(
                sidebar: .home,
                selectedArticleID: id,
                showsReadingInsights: true
            ) == .reader
        )
        #expect(
            IPadDetailColumnPolicy.detailContent(
                sidebar: .settings,
                selectedArticleID: nil,
                showsReadingInsights: true
            ) == .settings
        )
    }

    @Test func articleIntentDismissesReadingInsightsBeforeSelectionCanClear() {
        let selection = IPadArticleSelectionModel()
        let insights = IPadReadingInsightsPresentation()
        insights.present()
        let articleID = UUID()

        #expect(detail(selection: selection, insights: insights) == .readingInsights)

        IPadThreeColumnArticleRoute.accept(
            articleID: articleID,
            selection: selection,
            readingInsights: insights
        )
        #expect(insights.isPresented == false)
        #expect(detail(selection: selection, insights: insights) == .reader)

        selection.clear()
        #expect(detail(selection: selection, insights: insights) == .reader)
    }

    private func detail(
        selection: IPadArticleSelectionModel,
        insights: IPadReadingInsightsPresentation
    ) -> IPadDetailColumnContent {
        IPadDetailColumnPolicy.detailContent(
            sidebar: .home,
            selectedArticleID: selection.selectedArticleID,
            showsReadingInsights: insights.isPresented
        )
    }
}
