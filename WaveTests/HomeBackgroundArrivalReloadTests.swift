import Testing
@testable import Wave

struct HomeBackgroundArrivalReloadTests {
    @Test func emptyListReloadsWhenUnreadArticlesArrive() {
        #expect(HomeBackgroundArrivalReload.shouldReloadEmptyList(
            listIsEmpty: true, isLoadingMore: false, previousUnread: 0, currentUnread: 12
        ))
    }

    @Test func filledListIsLeftAloneWhenUnreadArticlesArrive() {
        #expect(!HomeBackgroundArrivalReload.shouldReloadEmptyList(
            listIsEmpty: false, isLoadingMore: false, previousUnread: 10, currentUnread: 30
        ))
    }

    @Test func emptyListIgnoresFallingUnreadCount() {
        #expect(!HomeBackgroundArrivalReload.shouldReloadEmptyList(
            listIsEmpty: true, isLoadingMore: false, previousUnread: 5, currentUnread: 0
        ))
    }

    @Test func emptyListWaitsWhileAPageIsLoading() {
        #expect(!HomeBackgroundArrivalReload.shouldReloadEmptyList(
            listIsEmpty: true, isLoadingMore: true, previousUnread: 0, currentUnread: 5
        ))
    }

    @Test func seedingEndReloadsWhileStillOnFirstPage() {
        #expect(HomeBackgroundArrivalReload.shouldReloadAfterSeeding(
            wasSeeding: true, isSeeding: false, hasLoadedAdditionalPage: false
        ))
    }

    @Test func seedingEndDoesNotReloadAfterLoadingAFurtherPage() {
        #expect(!HomeBackgroundArrivalReload.shouldReloadAfterSeeding(
            wasSeeding: true, isSeeding: false, hasLoadedAdditionalPage: true
        ))
    }

    @Test func seedingStartDoesNotReload() {
        #expect(!HomeBackgroundArrivalReload.shouldReloadAfterSeeding(
            wasSeeding: false, isSeeding: true, hasLoadedAdditionalPage: false
        ))
    }

    /// A first fetch that skips hidden rows moves the raw cursor past the
    /// page size without the reader paging. That must not block the reload.
    @Test func filteredFirstFetchStillAllowsReloadAfterSeeding() {
        let pageSize = 50
        let hidden = Array(repeating: false, count: 60)
        let visible = Array(repeating: true, count: 5)
        let source = hidden + visible
        let firstFetch = HomePagination.collectVisible(
            pageSize: pageSize,
            fetchChunk: { offset in Array(source.dropFirst(offset).prefix(pageSize)) },
            isVisible: { $0 }
        )
        #expect(firstFetch.rawConsumed > pageSize)
        #expect(firstFetch.articles.count == 5)
        #expect(HomeBackgroundArrivalReload.shouldReloadAfterSeeding(
            wasSeeding: true, isSeeding: false, hasLoadedAdditionalPage: false
        ))
    }

    @MainActor
    @Test func seedingStateTogglesBetweenBeginAndEnd() {
        let seeding = InitialFeedSeeding()
        #expect(!seeding.isRunning)
        seeding.begin()
        #expect(seeding.isRunning)
        seeding.end()
        #expect(!seeding.isRunning)
    }
}
