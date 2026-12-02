import Testing
@testable import Wave

/// B-052 / B-053: the scroll-to-top anchor rides on the first header row
/// instead of an empty row of its own.
struct HomeTopAnchorTests {

    @Test func welcomeRowLeadsOnPhone() {
        #expect(HomeTopAnchor.firstRow(showsWelcome: true, showsFeedFilter: true) == .welcome)
        #expect(HomeTopAnchor.firstRow(showsWelcome: true, showsFeedFilter: false) == .welcome)
    }

    @Test func feedFilterLeadsWhenWelcomeLivesInTheNavigationBar() {
        #expect(HomeTopAnchor.firstRow(showsWelcome: false, showsFeedFilter: true) == .feedFilter)
    }

    @Test func readFilterLeadsWithoutFeeds() {
        #expect(HomeTopAnchor.firstRow(showsWelcome: false, showsFeedFilter: false) == .readFilter)
    }

    @Test(arguments: [HomeTopAnchor.Row.welcome, .feedFilter, .readFilter])
    func exactlyTheFirstRowCarriesTheScrollTarget(_ first: HomeTopAnchor.Row) {
        let ids = [HomeTopAnchor.Row.welcome, .feedFilter, .readFilter].map {
            HomeTopAnchor.id(for: $0, first: first)
        }
        #expect(ids.filter { $0 == HomeTopAnchor.scrollTarget }.count == 1)
        #expect(Set(ids).count == ids.count)
        #expect(HomeTopAnchor.id(for: first, first: first) == HomeTopAnchor.scrollTarget)
    }
}
