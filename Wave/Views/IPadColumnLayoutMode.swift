import SwiftUI

/// iPad NavigationSplitView layout preference (F-009).
/// Default is three columns (F-008). Two columns restores sidebar + list with
/// reader push (pre-F-008). Local-only; not CloudKit-synced.
enum IPadColumnLayoutMode: String, CaseIterable, Hashable {
    case threeColumn
    case twoColumn

    /// Decode helper for unknown/missing raw values. Typed
    /// `@AppStorage(IPadColumnLayoutMode)` already falls back to its wrapped
    /// default; keep this for explicit decode paths and tests.
    static func resolved(from rawValue: String?) -> IPadColumnLayoutMode {
        rawValue.flatMap(IPadColumnLayoutMode.init(rawValue:)) ?? .threeColumn
    }

    var displayName: LocalizedStringResource {
        switch self {
        case .threeColumn: "Drei Spalten"
        case .twoColumn: "Zwei Spalten"
        }
    }

    var subtitle: LocalizedStringResource {
        switch self {
        case .threeColumn:
            "Sidebar, Artikelliste und Reader nebeneinander."
        case .twoColumn:
            "Sidebar und Liste; Artikel öffnen den Reader über der Liste."
        }
    }

    var icon: String {
        switch self {
        case .threeColumn: return "rectangle.split.3x1"
        case .twoColumn: return "sidebar.left"
        }
    }
}

/// Pure routing rule for F-009: three-column selects in the detail column;
/// two-column pushes onto the detail `NavigationPath`.
enum IPadArticleRouting {
    static func usesColumnSelection(_ mode: IPadColumnLayoutMode) -> Bool {
        mode == .threeColumn
    }
}

/// Rules for the moments the three-column split shows fewer than three
/// columns (B-039): portrait, where the columns float over the reader, and
/// any layout after the reader was left alone on screen.
enum IPadColumnOverlayPolicy {
    /// The columns float over the reader instead of sitting beside it when
    /// the detail column is as wide as the whole split view.
    nonisolated static func columnsOverlayDetail(detailWidth: CGFloat, containerWidth: CGFloat) -> Bool {
        containerWidth > 0 && detailWidth >= containerWidth - 1
    }

    /// Picking an article while the columns cover the reader should show the
    /// article, not leave it half hidden behind the list.
    nonisolated static func visibilityAfterSelectingArticle(
        current: NavigationSplitViewVisibility,
        columnsOverlayDetail: Bool
    ) -> NavigationSplitViewVisibility {
        columnsOverlayDetail ? .detailOnly : current
    }

    /// Narrowest reader that is still comfortable: the width of a small iPhone.
    nonisolated static let minimumReaderWidth: CGFloat = 320

    /// Whether the reader keeps a readable width beside sidebar and list.
    /// An unknown container (not measured yet) counts as wide enough.
    nonisolated static func readerFitsBesideAllColumns(
        containerWidth: CGFloat,
        sidebarWidth: CGFloat,
        listWidth: CGFloat
    ) -> Bool {
        containerWidth <= 0 || containerWidth - sidebarWidth - listWidth >= minimumReaderWidth
    }

    /// With the reader alone on screen it needs its own way back to the list:
    /// the hero reader hides the navigation bar and with it the system toggle.
    nonisolated static func readerNeedsListReveal(_ visibility: NavigationSplitViewVisibility) -> Bool {
        visibility == .detailOnly
    }
}

/// Window-local owner of the split view's column visibility. The split view
/// binds to it, the article list reports picks to it, and the reader asks it
/// for the way back to the list (B-039).
@MainActor
@Observable
final class IPadColumnPresentation {
    var columnVisibility: NavigationSplitViewVisibility = .all
    /// Layout measurements, read only when a row is picked. Not observed:
    /// a width change alone must never rebuild or re-decide anything.
    @ObservationIgnored var splitWidth: CGFloat = 0
    @ObservationIgnored var detailWidth: CGFloat = 0

    /// iOS 18 squeezes all three columns into any width and leaves the reader
    /// a cut-off strip in portrait (B-106). iOS 26 and later hide the sidebar
    /// themselves, so they never need this. Only hides: turning the iPad to
    /// landscape brings the sidebar back on iOS 18 without our help.
    ///
    /// Call when the window width changes and when an article opens, not for
    /// every layout pass: the user must be able to open the sidebar anyway.
    func fitSidebar(containerWidth: CGFloat, sidebarWidth: CGFloat, listWidth: CGFloat) {
        let fits = IPadColumnOverlayPolicy.readerFitsBesideAllColumns(
            containerWidth: containerWidth,
            sidebarWidth: sidebarWidth,
            listWidth: listWidth
        )
        if !fits, columnVisibility == .all {
            columnVisibility = .doubleColumn
        }
    }

    var readerNeedsListReveal: Bool {
        IPadColumnOverlayPolicy.readerNeedsListReveal(columnVisibility)
    }

    func revealList() {
        columnVisibility = .doubleColumn
    }

    /// Call for every pick in the article list. The list is on screen at
    /// that moment, so the measured widths describe the current layout.
    func articlePickedFromList() {
        columnVisibility = IPadColumnOverlayPolicy.visibilityAfterSelectingArticle(
            current: columnVisibility,
            columnsOverlayDetail: IPadColumnOverlayPolicy.columnsOverlayDetail(
                detailWidth: detailWidth,
                containerWidth: splitWidth
            )
        )
    }

    nonisolated deinit { }
}

extension EnvironmentValues {
    /// Nil on iPhone and in the two-column layout.
    @Entry var iPadColumnPresentation: IPadColumnPresentation? = nil
}
