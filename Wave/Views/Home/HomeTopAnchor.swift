import Foundation

/// Scroll-to-top anchor for the Home header section. The anchor is the ID of
/// whichever header row is currently first, so it needs no row of its own.
nonisolated enum HomeTopAnchor {
    enum Row: String {
        case welcome, feedFilter, readFilter
    }

    static let scrollTarget = "homeTop"

    static func firstRow(showsWelcome: Bool, showsFeedFilter: Bool) -> Row {
        if showsWelcome { return .welcome }
        if showsFeedFilter { return .feedFilter }
        return .readFilter
    }

    static func id(for row: Row, first: Row) -> String {
        row == first ? scrollTarget : "homeHeader.\(row.rawValue)"
    }
}
