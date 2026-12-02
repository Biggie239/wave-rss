import Testing
import Foundation
@testable import Wave

struct HomeSourceFilterTests {

    @Test func allScopeShowsOrphansAndShowInHomeFeedsOnly() {
        let filter = HomeSourceFilter.all
        #expect(filter.isArticleVisible(articleFeedID: nil, feedShowInHome: nil, feedFolderID: nil))
        #expect(filter.isArticleVisible(articleFeedID: UUID(), feedShowInHome: true, feedFolderID: nil))
        #expect(filter.isArticleVisible(articleFeedID: UUID(), feedShowInHome: false, feedFolderID: nil) == false)
    }

    @Test func folderScopeIgnoresShowInHomeAndHidesOrphans() {
        let folderID = UUID()
        let filter = HomeSourceFilter.folder(folderID)

        #expect(filter.isArticleVisible(articleFeedID: nil, feedShowInHome: nil, feedFolderID: nil) == false)
        #expect(filter.isArticleVisible(
                articleFeedID: UUID(),
                feedShowInHome: false,
                feedFolderID: folderID
            ))
        #expect(filter.isArticleVisible(
                articleFeedID: UUID(),
                feedShowInHome: true,
                feedFolderID: UUID()
            ) == false)
    }

    @Test func sanitizeClearsEmptyFolderSelection() {
        let folderID = UUID()
        let stale = HomeSourceFilter.folder(folderID)
        let sanitized = HomeSourceFilter.sanitized(
            stale,
            feedIDs: [UUID()],
            folderIDs: [folderID],
            folderIDsWithFeeds: []
        )
        #expect(sanitized == .all)
    }

    @Test func sanitizeKeepsFolderWithFeeds() {
        let folderID = UUID()
        let selected = HomeSourceFilter.folder(folderID)
        let sanitized = HomeSourceFilter.sanitized(
            selected,
            feedIDs: [UUID()],
            folderIDs: [folderID],
            folderIDsWithFeeds: [folderID]
        )
        #expect(sanitized == selected)
    }

    @Test func feedScopeMatchesExactID() {
        let id = UUID()
        let filter = HomeSourceFilter.feed(id)
        #expect(filter.isArticleVisible(articleFeedID: id, feedShowInHome: false, feedFolderID: nil))
        #expect(filter.isArticleVisible(articleFeedID: UUID(), feedShowInHome: true, feedFolderID: nil) == false)
    }

    @Test func sanitizeClearsMissingFeedSelection() {
        let gone = UUID()
        let stale = HomeSourceFilter.feed(gone)
        let sanitized = HomeSourceFilter.sanitized(
            stale,
            feedIDs: [UUID()],
            folderIDs: [],
            folderIDsWithFeeds: []
        )
        #expect(sanitized == .all)
    }
}
