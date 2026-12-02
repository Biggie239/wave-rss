import CoreGraphics

enum TabBarVisibilityAction: Equatable {
    case show
    case hide
    case none
}

struct TabBarAutoHideEngine {
    private(set) var accumulatedDelta: CGFloat = 0

    let hideThreshold: CGFloat
    let showThreshold: CGFloat
    let minimumDelta: CGFloat
    let topVisibleOffset: CGFloat

    init(
        hideThreshold: CGFloat = 15,
        showThreshold: CGFloat = 10,
        minimumDelta: CGFloat = 0.75,
        topVisibleOffset: CGFloat = 6
    ) {
        self.hideThreshold = hideThreshold
        self.showThreshold = showThreshold
        self.minimumDelta = minimumDelta
        self.topVisibleOffset = topVisibleOffset
    }

    mutating func nextAction(
        oldOffset: CGFloat,
        newOffset: CGFloat,
        autoHideEnabled: Bool,
        isVisible: Bool
    ) -> TabBarVisibilityAction {
        guard autoHideEnabled else {
            accumulatedDelta = 0
            return isVisible ? .none : .show
        }

        let delta = newOffset - oldOffset

        // Near the top we always keep the tab bar visible, including overscroll bounce.
        if newOffset <= topVisibleOffset {
            accumulatedDelta = 0
            return isVisible ? .none : .show
        }

        guard abs(delta) >= minimumDelta else { return .none }

        // Reset accumulation on direction change to avoid stale momentum.
        if (delta > 0 && accumulatedDelta < 0) || (delta < 0 && accumulatedDelta > 0) {
            accumulatedDelta = 0
        }

        accumulatedDelta += delta

        if accumulatedDelta > hideThreshold && isVisible {
            accumulatedDelta = 0
            return .hide
        }

        // Outside the top zone, upward motion can hide a currently visible bar.
        // A hidden bar remains hidden until an explicit show path (top-zone/app event) occurs.
        if accumulatedDelta < -showThreshold && isVisible {
            accumulatedDelta = 0
            return .hide
        }

        return .none
    }
}
