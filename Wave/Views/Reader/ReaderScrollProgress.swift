import CoreGraphics

/// Reader scroll metrics and the reading-progress math built on them.
///
/// Progress is measured against the *scrollable* distance between the two
/// resting points, so the bottom of an article is 100 %. Dividing by the
/// full content height instead would cap a phone-length article at a few
/// percent and never pass the 5 % save threshold.
///
/// `viewportHeight` is `ScrollGeometry.containerSize.height`, which is
/// already the visible height *inside* the content insets. Measured in the
/// no-hero reader on iPhone 17 / iOS 27: container 724 pt, insets 116 pt
/// top and 34 pt bottom, content 1749 pt; the bottom resting point is at
/// `offset` 1026 ≈ content − container. Adding the insets again would stop
/// the bar at 87 %.
nonisolated struct ReaderScrollMetrics: Equatable, Sendable {
    /// Distance scrolled from the top resting point (raw content offset
    /// plus the top inset).
    var offset: CGFloat
    var contentHeight: CGFloat
    /// Visible height inside the insets (`containerSize.height`).
    var viewportHeight: CGFloat

    static let zero = ReaderScrollMetrics(offset: 0, contentHeight: 0, viewportHeight: 0)

    var scrollableHeight: CGFloat { max(contentHeight - viewportHeight, 0) }

    /// 0 … 1. An article that fits on one screen has nothing to scroll and
    /// reports 0, so it is never saved as "in progress".
    var progress: Double {
        guard scrollableHeight > 0 else { return 0 }
        return Double(min(max(offset / scrollableHeight, 0), 1))
    }

    /// Offset that shows a saved `progress` again, or `nil` while the layout
    /// is not scrollable yet. Same scale as `offset` and as
    /// `ScrollPosition.scrollTo(y:)`, which also counts from the top resting
    /// point (measured: `scrollTo(y: 343)` under a 116 pt inset reads back
    /// as `offset` 343).
    func offset(forProgress progress: Double) -> CGFloat? {
        guard scrollableHeight > 0 else { return nil }
        return scrollableHeight * CGFloat(min(max(progress, 0), 1))
    }
}

/// When to put the reader back at a saved position.
///
/// Content arrives in stages — summary, then extracted full text, then
/// structured blocks and images — and every stage changes the height. A
/// one-shot restore would land on the first, shorter layout and stay there.
/// The plan keeps following layout changes until the person scrolls
/// themselves; from then on it never moves the view again.
nonisolated struct ReaderRestorePlan: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        /// Saved progress waiting for a scrollable layout.
        case pending(Double)
        /// Applied at least once; re-applied when the layout grows.
        case following(Double)
    }

    private(set) var phase: Phase = .idle

    /// Below this a saved position counts as "not started".
    static let minimumProgress = 0.05

    mutating func load(savedProgress: Double) {
        phase = savedProgress > Self.minimumProgress ? .pending(savedProgress) : .idle
    }

    /// Call on every layout change. Returns the offset to scroll to
    /// (`ScrollPosition.scrollTo(y:)`), or `nil` when nothing should move.
    mutating func target(for metrics: ReaderScrollMetrics) -> CGFloat? {
        let progress: Double
        switch phase {
        case .idle: return nil
        case .pending(let saved), .following(let saved): progress = saved
        }
        guard let y = metrics.offset(forProgress: progress) else { return nil }
        phase = .following(progress)
        return y
    }

    /// The person touched the scroll view: their position wins from now on.
    mutating func userDidTakeOver() {
        phase = .idle
    }
}
