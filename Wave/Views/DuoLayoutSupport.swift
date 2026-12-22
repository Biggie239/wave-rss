import SwiftUI

// MARK: - Compact path reset (F-015)

/// Hinge reading for the Duo shell. Tent (`.partial`) is intentionally not its own layout.
enum DuoHingePhase: Equatable, Sendable {
    /// No folding display (iPhone, iPad) or the hinge left the hierarchy.
    case unavailable
    /// Outer display.
    case closed
    /// Open flat. Portrait is book; landscape is widescreen.
    case fullyOpen
    /// Tent / partially folded. No product layout yet.
    case partial
    case unknown

    @available(iOS 27.1, *)
    init(status: UIHinge.Status?) {
        switch status {
        case nil:
            self = .unavailable
        case .closed:
            self = .closed
        case .fullyOpen:
            self = .fullyOpen
        case .partiallyOpen:
            self = .partial
        case .unknown:
            self = .unknown
        @unknown default:
            self = .unknown
        }
    }
}

/// Inputs that choose the phone tab shell or the iPad split.
struct AppShellSnapshot: Equatable {
    var horizontalSizeClass: UserInterfaceSizeClass?
    var isLandscape: Bool = false
    var idiom: UIUserInterfaceIdiom = .pad
    var hinge: DuoHingePhase = .unavailable
}

/// Pure rule for clearing iPhone `NavigationPath`s when the live shell actually
/// changes. Slice 2 arms `LayoutContinuityStore` before clear so the newly
/// mounted graph can restore the open article.
enum CompactNavigationReset {
    /// `true` when a settled window moves between the phone tab shell and the
    /// iPad split. Book and the outer display stay on the phone stack. A
    /// first-frame `nil` size class does not clear.
    static func shouldClearPaths(from old: AppShellSnapshot, to new: AppShellSnapshot) -> Bool {
        guard old.horizontalSizeClass != nil, new.horizontalSizeClass != nil else { return false }
        return AppShellPolicy.usesPadSplit(old) != AppShellPolicy.usesPadSplit(new)
    }
}

/// Which root Wave mounts.
///
/// Widescreen open (hinge fully open, landscape, regular width) uses the iPad split.
/// Book (open, portrait) and the outer display stay on the iPhone tab shell.
/// Tent has no shell of its own and stays on the phone tabs until there is a design.
/// A phone without a hinge never becomes the iPad split, including landscape Plus/Max.
enum AppShellPolicy {
    static func usesPadSplit(_ snapshot: AppShellSnapshot) -> Bool {
        guard snapshot.horizontalSizeClass == .regular else { return false }
        switch snapshot.hinge {
        case .fullyOpen:
            return snapshot.isLandscape
        case .closed, .partial:
            return false
        case .unavailable, .unknown:
            return snapshot.idiom == .pad
        }
    }

    static func usesPhoneTabs(_ snapshot: AppShellSnapshot) -> Bool {
        guard snapshot.horizontalSizeClass != nil else { return false }
        return !usesPadSplit(snapshot)
    }
}

private struct PadSplitShellKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set on the iPad split root (iPad, and Duo widescreen). Book and the outer
    /// display leave this false so Home and Settings keep iPhone navigation.
    var wavePadSplitShell: Bool {
        get { self[PadSplitShellKey.self] }
        set { self[PadSplitShellKey.self] = newValue }
    }
}

/// Observes `UIHinge` once the view is in a window. No-op below iOS 27.1.
struct DuoHingeProbe: UIViewRepresentable {
    var onChange: (DuoHingePhase) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        if #available(iOS 27.1, *) {
            let coordinator = context.coordinator
            let interaction = UIHingeInteraction { _, update in
                let phase = DuoHingePhase(status: update.hinge?.status)
                Task { @MainActor in
                    coordinator.onChange(phase)
                }
            }
            view.addInteraction(interaction)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onChange = onChange
    }

    final class Coordinator {
        var onChange: (DuoHingePhase) -> Void
        init(onChange: @escaping (DuoHingePhase) -> Void) {
            self.onChange = onChange
        }
    }
}

// MARK: - Layout continuity (F-015 Slice 2 / reader-first)

/// Sticky handoff across Compact↔Regular remounts for one scene.
/// `ContentView` owns an instance in `@State`. `ReadingProgress` remains the
/// scroll source of truth once the same article is opened again.
///
/// The store follows the readers themselves, not the navigation around
/// them: every `ReaderView` registers when it appears and signs off when it
/// disappears. Only a reader that is on screen at the swap is handed over,
/// so one the user already closed does not come back (B-044).
@MainActor
final class LayoutContinuityStore {
    private struct OpenReader {
        let token: Int
        let articleID: UUID
    }

    /// Readers on screen in this scene, oldest first. More than one when an
    /// intent pushes an article over an open reader.
    private var openReaders: [OpenReader] = []
    private var nextToken = 0

    /// Section the reader is in, kept in compact-tab terms. Both shells
    /// report it so the other one can open on the same section.
    private(set) var lastSection: AppTab = .home

    private var pendingRestoreArticleID: UUID?

    /// The article of the frontmost reader, if one is on screen.
    var openArticleID: UUID? { openReaders.last?.articleID }

    /// Call from the reader's `onAppear`. Keep the token for `readerDisappeared`.
    func readerAppeared(_ articleID: UUID) -> Int {
        nextToken += 1
        openReaders.append(OpenReader(token: nextToken, articleID: articleID))
        return nextToken
    }

    /// Call from the reader's `onDisappear`.
    ///
    /// The sign-off takes effect on the next main-actor turn. A shell swap
    /// removes the old reader in the same update that arms the restore, and
    /// SwiftUI does not promise which callback runs first; either way the
    /// arming still sees the reader. A token only ever removes its own
    /// reader, so a late sign-off cannot drop the reader the new shell opened.
    @discardableResult
    func readerDisappeared(_ token: Int) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            self?.openReaders.removeAll { $0.token == token }
        }
    }

    func noteSection(_ section: AppTab) {
        lastSection = section
    }

    /// Call immediately before clearing compact paths / remounting graphs.
    func armRestoreFromOpenReader() {
        pendingRestoreArticleID = openArticleID
    }

    /// One-shot consume for the newly mounted compact or regular graph.
    func consumePendingRestore() -> UUID? {
        defer { pendingRestoreArticleID = nil }
        return pendingRestoreArticleID
    }

    nonisolated deinit {}
}

/// Scene-owned presentation of the add-feed sheet (B-048). `ContentView`
/// presents it from above the shell swap, so the sheet and what the user
/// typed into it survive folding and unfolding; the shells only ask for it.
@MainActor
@Observable
final class AddFeedPresentation {
    var isPresented = false

    nonisolated deinit {}
}

/// Scene-owned presentation of the Daily Digest (B-100). Same reason as
/// `AddFeedPresentation`: presented by a Home screen, it was dismissed
/// together with that shell when the iPhone Duo was folded or unfolded.
///
/// Because the cover outlives the shells, nothing may navigate beneath it:
/// an article opened there is invisible and lost with the next fold.
@MainActor
@Observable
final class DailyDigestPresentation {
    var isPresented = false
    /// Counts completed dismissals. Whichever Home is mounted by then
    /// refreshes its list, not necessarily the one that opened the digest.
    private(set) var dismissalCount = 0
    /// From the cover's first appearance until its dismissal has finished.
    /// `isPresented` already turns `false` when the closing animation starts.
    @ObservationIgnored private var coversShell = false
    /// The latest route this window claimed and is holding back.
    @ObservationIgnored private var waitingRoute: ArticleRoute?

    func didAppear() {
        coversShell = true
    }

    /// Asks whether a claimed route has to wait, and closes the digest for it.
    ///
    /// While this returns `true` the route stays pending. Both shells try the
    /// claim again once `dismissalCount` changes. A reader inside the open
    /// digest that already shows the article keeps the digest open.
    ///
    /// - Parameter coveredArticleID: the article open beneath the digest. It
    ///   counts as visible, but the user cannot see it.
    func holdsBack(_ route: ArticleRoute, in routeCenter: IntentRouteCenter, coveredArticleID: UUID?) -> Bool {
        if isPresented {
            let opensElsewhere = coveredArticleID == route.articleID
                || IntentRouteCenter.shouldNavigate(route: route, visibleArticleIDs: routeCenter.visibleArticleIDs)
            guard opensElsewhere else { return false }
            isPresented = false
        }
        // Never on screen means no dismissal will be reported: do not wait.
        guard coversShell else { return false }
        waitingRoute = route
        routeCenter.holdBackClaimedRoute()
        return true
    }

    /// Re-arms the claim before the count changes, so whichever shell is
    /// mounted by then can take the route over.
    func didDismiss(routeCenter: IntentRouteCenter) {
        coversShell = false
        if let waitingRoute, routeCenter.pendingArticleRoute == waitingRoute {
            routeCenter.rearmNavigationClaimIfPending()
        }
        waitingRoute = nil
        dismissalCount += 1
    }

    nonisolated deinit {}
}

/// Pure helpers for continuity decisions (unit-tested).
enum LayoutContinuityPolicy {
    /// Reader-first: a pending article ID is enough to open the reader in the
    /// destination layout (regular detail selection or compact Home push).
    static func shouldRestoreReader(pendingArticleID: UUID?) -> Bool {
        pendingArticleID != nil
    }

    /// Tent/Laptop / open-regular preference: keep Home as the list context
    /// so three-column selection + reader detail stay coherent.
    static var preferredRegularSidebar: SidebarItem { .home }

    static var preferredCompactTab: AppTab { .home }

    /// Section to open in the phone tab shell when no reader is restored.
    /// Search has no tab of its own in the iOS 18 fallback bar, so it falls
    /// back to Home rather than to an empty screen.
    static func compactTab(forSidebar item: SidebarItem?) -> AppTab {
        switch item {
        case .feeds, .feed, .folder: .feeds
        case .saved: .saved
        case .settings: .settings
        case .home, .search, nil: .home
        }
    }

    /// Section to open in the iPad split when no reader is restored.
    static func sidebarItem(forCompactTab tab: AppTab) -> SidebarItem {
        switch tab {
        case .home: .home
        case .feeds: .feeds
        case .saved: .saved
        case .settings: .settings
        case .search: .search
        }
    }
}

/// Arm, then consume once on the newly mounted shell. A second consume is nil,
/// including when the caller cannot fetch the article.
enum LayoutContinuityHandoff {
    static func restoredArticleID(from store: LayoutContinuityStore) -> UUID? {
        let articleID = store.consumePendingRestore()
        guard LayoutContinuityPolicy.shouldRestoreReader(pendingArticleID: articleID) else { return nil }
        return articleID
    }
}

private struct LayoutContinuityKey: EnvironmentKey {
    static let defaultValue: LayoutContinuityStore? = nil
}

extension EnvironmentValues {
    /// Scene-owned reader handoff. Nil outside a `ContentView` scene.
    var layoutContinuity: LayoutContinuityStore? {
        get { self[LayoutContinuityKey.self] }
        set { self[LayoutContinuityKey.self] = newValue }
    }
}

// MARK: - Reserved regions (iOS 27.1)

/// Snapshot of a `ReservedRegion` the layout math can test without the 27.1 type.
/// `frame` matches UIKit: the keep-out rect already includes the interactive margins.
nonisolated struct DuoReservedRegion: Equatable, Sendable {
    var frame: CGRect
    var isActive: Bool
    var kind: Kind

    nonisolated enum Kind: Equatable, Sendable {
        case occlusion
        case division
    }
}

/// Edge clearance plus whether custom chrome should split around an interior hinge.
nonisolated struct ReservedRegionLayoutResult: Equatable, Sendable {
    var clearance: EdgeInsets
    var splitsAroundDivision: Bool

    nonisolated static let inactive = ReservedRegionLayoutResult(
        clearance: EdgeInsets(),
        splitsAroundDivision: false
    )
}

/// Pure layout for live `GeometryProxy.reservedRegions` (occlusion vs division).
nonisolated enum ReservedRegionLayout {
    private nonisolated static let edgeSlop: CGFloat = 1

    nonisolated static func evaluate(
        container: CGRect,
        regions: [DuoReservedRegion]
    ) -> ReservedRegionLayoutResult {
        guard !container.isEmpty, container.isNull == false else { return .inactive }

        var leading: CGFloat = 0
        var trailing: CGFloat = 0
        var top: CGFloat = 0
        var bottom: CGFloat = 0
        var splits = false

        for region in regions where region.isActive {
            let frame = region.frame
            guard frame.intersects(container) else { continue }
            let overlap = frame.intersection(container)
            guard overlap.isNull == false, overlap.isEmpty == false else { continue }

            let touchesLeading = frame.minX <= container.minX + edgeSlop
            let touchesTrailing = frame.maxX >= container.maxX - edgeSlop
            let touchesTop = frame.minY <= container.minY + edgeSlop
            let touchesBottom = frame.maxY >= container.maxY - edgeSlop

            // Interior hinge: split the chrome. Do not turn it into a half-screen inset.
            if region.kind == .division, crossesInterior(container: container, frame: frame) {
                splits = true
                continue
            }

            if touchesLeading && !touchesTrailing {
                leading = max(leading, overlap.maxX - container.minX)
            }
            if touchesTrailing && !touchesLeading {
                trailing = max(trailing, container.maxX - overlap.minX)
            }
            if touchesTop && !touchesBottom {
                top = max(top, overlap.maxY - container.minY)
            }
            if touchesBottom && !touchesTop {
                bottom = max(bottom, container.maxY - overlap.minY)
            }
        }

        return ReservedRegionLayoutResult(
            clearance: EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing),
            splitsAroundDivision: splits
        )
    }

    /// Reads both public region kinds. Inactive regions stay out (default query).
    nonisolated static func measure(_ proxy: GeometryProxy) -> ReservedRegionLayoutResult {
        guard #available(iOS 27.1, *) else { return .inactive }
        let container = CGRect(origin: .zero, size: proxy.size)
        let divisions = proxy.reservedRegions(kind: .division).map {
            DuoReservedRegion(frame: $0.frame, isActive: $0.isActive, kind: .division)
        }
        let occlusions = proxy.reservedRegions(kind: .occlusion).map {
            DuoReservedRegion(frame: $0.frame, isActive: $0.isActive, kind: .occlusion)
        }
        return evaluate(container: container, regions: divisions + occlusions)
    }

    /// True when a divider crosses the container without hugging its outer edges.
    private nonisolated static func crossesInterior(container: CGRect, frame: CGRect) -> Bool {
        let spansVertical = frame.minY <= container.minY + edgeSlop
            && frame.maxY >= container.maxY - edgeSlop
        let spansHorizontal = frame.minX <= container.minX + edgeSlop
            && frame.maxX >= container.maxX - edgeSlop
        if spansVertical && !spansHorizontal {
            let touchesLeading = frame.minX <= container.minX + edgeSlop
            let touchesTrailing = frame.maxX >= container.maxX - edgeSlop
            return !touchesLeading && !touchesTrailing
        }
        if spansHorizontal && !spansVertical {
            let touchesTop = frame.minY <= container.minY + edgeSlop
            let touchesBottom = frame.maxY >= container.maxY - edgeSlop
            return !touchesTop && !touchesBottom
        }
        return false
    }
}

/// Fixed chrome that stays an `HStack` until an interior division crosses it,
/// then uses `ArrangementView` so the two clusters sit on either side of the hinge.
struct DuoFoldChrome<Flat: View, Primary: View, Secondary: View>: View {
    @ViewBuilder var flat: () -> Flat
    @ViewBuilder var primary: () -> Primary
    @ViewBuilder var secondary: () -> Secondary
    @State private var layout = ReservedRegionLayoutResult.inactive

    var body: some View {
        chrome
            .padding(layout.clearance)
            .onGeometryChange(for: ReservedRegionLayoutResult.self, of: ReservedRegionLayout.measure) { layout = $0 }
    }

    @ViewBuilder
    private var chrome: some View {
        if layout.splitsAroundDivision {
            splitChrome
        } else {
            flat()
        }
    }

    @ViewBuilder
    private var splitChrome: some View {
        if #available(iOS 27.1, *) {
            ArrangementView(primary: primary, secondary: secondary)
                .arrangementViewStyle(.split.axes([.horizontal, .vertical]))
        } else {
            flat()
        }
    }
}

/// Pads interactive chrome out of edge occlusions. No-op below iOS 27.1 and
/// when nothing reserved intersects. Does not rewrite a center hinge into insets.
private struct ReservedRegionClearanceModifier: ViewModifier {
    @State private var clearance = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .padding(clearance)
            .onGeometryChange(for: EdgeInsets.self, of: Self.measure) { clearance = $0 }
    }

    private nonisolated static func measure(_ proxy: GeometryProxy) -> EdgeInsets {
        ReservedRegionLayout.measure(proxy).clearance
    }
}

// MARK: - View helpers

extension View {
    /// Extends hero/background media under adjacent system regions (vertical
    /// bars, sidebar). Available iOS 26+; no-op on older deployment.
    @ViewBuilder
    func waveBackgroundExtensionEffect() -> some View {
        if #available(iOS 26.0, *) {
            self.backgroundExtensionEffect()
        } else {
            self
        }
    }

    /// Adds padding matching the current safe-area insets on the given edges.
    /// Use on interactive chrome that sits over full-bleed media (hero nav,
    /// lightbox caption) — not on content that is already inside the safe area.
    func waveInteractiveSafeAreaPadding(_ edges: Edge.Set = .all) -> some View {
        self.safeAreaPadding(edges)
    }

    /// Shifts fixed chrome off camera/bezel regions reported by iOS 27.1.
    /// Older systems keep the view unchanged.
    func waveReservedRegionClearance() -> some View {
        modifier(ReservedRegionClearanceModifier())
    }
}
