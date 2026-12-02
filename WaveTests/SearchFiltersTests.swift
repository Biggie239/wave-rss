import Testing
import Foundation
@testable import Wave

@MainActor
struct SearchFiltersTests {
    @Test func activeFilterCountIsZeroForDefaultFilters() {
        let filters = SearchFilters(
            feed: nil,
            folder: nil,
            readStatus: .all,
            starredOnly: false,
            downloadedOnly: false,
            dateRange: .all
        )

        #expect(filters.activeFilterCount == 0)
        #expect(filters.hasActiveFilters == false)
    }

    @Test func activeFilterCountCountsEachEnabledFilter() {
        let filters = SearchFilters(
            feed: RSSFeed(title: "Feed", url: URL(string: "https://example.com")!),
            folder: Folder(name: "Tech", colorHex: "#3B82F6"),
            readStatus: .unread,
            starredOnly: true,
            downloadedOnly: true,
            dateRange: .thisWeek
        )

        #expect(filters.activeFilterCount == 6)
        #expect(filters.hasActiveFilters)
    }

    @Test func activeFilterCountIgnoresAllSentinelValues() {
        let filters = SearchFilters(
            feed: nil,
            folder: nil,
            readStatus: .all,
            starredOnly: false,
            downloadedOnly: false,
            dateRange: .all
        )

        #expect(filters.activeFilterCount == 0)
    }
}
