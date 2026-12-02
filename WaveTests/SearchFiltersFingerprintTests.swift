import Testing
import Foundation
@testable import Wave

/// Locks the `SearchFilters.fingerprint` contract used by
/// `SearchView.scheduleSearch` to detect stale results when the user
/// changes filters mid-flight. Two filter states with the same
/// fingerprint must be treated as identical (search results
/// interchangeable); two with different fingerprints must compare
/// unequal so the snapshot guard rejects late-arriving stale data.
///
/// Note: we can't construct `SearchFilters` with concrete `RSSFeed` /
/// `Folder` here — those are `@Model` classes that need a
/// ModelContext. The fingerprint design is ID-based, so we test the
/// non-feed/non-folder dimensions plus the empty-default case
/// directly. Feed/folder ID coverage is implicit via the per-tag
/// `.uuidString ?? "-"` branch already exercised by manual smoke
/// testing on the simulator.
struct SearchFiltersFingerprintTests {

    @Test func defaultFiltersHaveStableFingerprint() {
        let f1 = SearchFilters()
        let f2 = SearchFilters()
        #expect(f1.fingerprint == f2.fingerprint)
    }

    @Test func readStatusChangesFingerprint() {
        let unread = SearchFilters(readStatus: .unread)
        let read = SearchFilters(readStatus: .read)
        #expect(unread.fingerprint != read.fingerprint)
    }

    @Test func starredOnlyChangesFingerprint() {
        let on = SearchFilters(starredOnly: true)
        let off = SearchFilters(starredOnly: false)
        #expect(on.fingerprint != off.fingerprint)
    }

    @Test func downloadedOnlyChangesFingerprint() {
        let on = SearchFilters(downloadedOnly: true)
        let off = SearchFilters(downloadedOnly: false)
        #expect(on.fingerprint != off.fingerprint)
    }

    @Test func dateRangeChangesFingerprint() {
        let today = SearchFilters(dateRange: .today)
        let week = SearchFilters(dateRange: .thisWeek)
        let month = SearchFilters(dateRange: .thisMonth)
        let all = SearchFilters(dateRange: .all)
        let prints = Set([today.fingerprint, week.fingerprint, month.fingerprint, all.fingerprint])
        #expect(prints.count == 4)
    }

    @Test func nilStarredAndExplicitFalseShareFingerprint() {
        // The fingerprint is "did the user actively flip this on?" —
        // both nil and explicit `false` mean "not active".
        let nilCase = SearchFilters(starredOnly: nil)
        let falseCase = SearchFilters(starredOnly: false)
        #expect(nilCase.fingerprint == falseCase.fingerprint)
    }

    @Test func fingerprintIsDeterministic() {
        // Fire it many times — must be the same string each time.
        let f = SearchFilters(readStatus: .unread, starredOnly: true, dateRange: .thisWeek)
        let prints = (0..<32).map { _ in f.fingerprint }
        #expect(Set(prints).count == 1)
    }
}
