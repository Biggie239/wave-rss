import CoreGraphics
import Testing
@testable import Wave

struct ReaderScrollMetricsTests {
    /// Measured in the simulator for B-084: 993 pt of content in an 840 pt
    /// viewport. Scrolled to the end, the old formula (offset / content)
    /// reported 15 %; the reader must report 100 %.
    @Test func bottomOfArticleIsFullProgress() {
        let metrics = ReaderScrollMetrics(offset: 153, contentHeight: 993, viewportHeight: 840)
        #expect(metrics.progress == 1)
    }

    @Test(arguments: [
        (CGFloat(0), 0.0),
        (CGFloat(500), 0.5),
        (CGFloat(1000), 1.0),
        (CGFloat(-80), 0.0),   // rubber-band above the top
        (CGFloat(1200), 1.0),  // rubber-band below the end
    ])
    func progressIsClampedFractionOfScrollableDistance(offset: CGFloat, expected: Double) {
        let metrics = ReaderScrollMetrics(offset: offset, contentHeight: 1800, viewportHeight: 800)
        #expect(metrics.progress == expected)
    }

    @Test func articleThatFitsOnScreenHasNoProgressAndNoRestoreTarget() {
        let metrics = ReaderScrollMetrics(offset: 0, contentHeight: 600, viewportHeight: 800)
        #expect(metrics.progress == 0)
        #expect(metrics.offset(forProgress: 0.4) == nil)
    }

    @Test func unmeasuredLayoutHasNoRestoreTarget() {
        #expect(ReaderScrollMetrics.zero.offset(forProgress: 0.35) == nil)
    }

    @Test func restoreTargetRoundTripsToSavedProgress() throws {
        let layout = ReaderScrollMetrics(offset: 0, contentHeight: 4200, viewportHeight: 800)
        let target = try #require(layout.offset(forProgress: 0.35))
        let restored = ReaderScrollMetrics(offset: target, contentHeight: 4200, viewportHeight: 800)
        #expect(abs(restored.progress - 0.35) < 0.0001)
    }

    @Test func savedProgressStepsPastTheFivePercentThresholdEarlyInALongRead() {
        // A 1,100-word article on a phone: ~6,000 pt of content. One screen
        // of scrolling must already count as reading.
        let metrics = ReaderScrollMetrics(offset: 800, contentHeight: 6000, viewportHeight: 840)
        #expect(metrics.progress > 0.05)
    }
}

struct ReaderScrollMetricsInsetTests {
    /// Measured in the no-hero reader (iPhone 17, iOS 27): the container
    /// height already excludes the 116 pt top and 34 pt bottom insets, and
    /// the bottom resting point is offset 1026. That must read as 100 %.
    @Test func measuredNoHeroBottomIsFullProgress() {
        let metrics = ReaderScrollMetrics(offset: 1026, contentHeight: 1749, viewportHeight: 724)
        #expect(metrics.progress == 1)
        #expect(metrics.scrollableHeight == 1025)
    }

    @Test(arguments: [(CGFloat(0), 0.0), (CGFloat(512.5), 0.5), (CGFloat(1025), 1.0)])
    func startMiddleAndEnd(offset: CGFloat, expected: Double) {
        let metrics = ReaderScrollMetrics(offset: offset, contentHeight: 1749, viewportHeight: 724)
        #expect(metrics.progress == expected)
    }

    /// Measured: left at offset 438 (42.7 %); the restore must aim at 438
    /// again, not at 438 minus the 116 pt top inset.
    @Test func restoreTargetMatchesTheSavedOffset() throws {
        let layout = ReaderScrollMetrics(offset: 0, contentHeight: 1749, viewportHeight: 724)
        let target = try #require(layout.offset(forProgress: 438.0 / 1025.0))
        #expect(abs(target - 438) < 0.001)
    }
}

struct ReaderRestorePlanTests {
    private func layout(content: CGFloat) -> ReaderScrollMetrics {
        ReaderScrollMetrics(offset: 0, contentHeight: content, viewportHeight: 800)
    }

    @Test func tinySavedProgressDoesNotRestore() {
        var plan = ReaderRestorePlan()
        plan.load(savedProgress: 0.03)
        #expect(plan.target(for: layout(content: 5000)) == nil)
    }

    @Test func waitsForAScrollableLayout() {
        var plan = ReaderRestorePlan()
        plan.load(savedProgress: 0.5)
        #expect(plan.target(for: .zero) == nil)
        #expect(plan.target(for: layout(content: 600)) == nil)
        #expect(plan.target(for: layout(content: 1800)) == 500)
    }

    /// Review on PR #163: the summary shows first, the full text later.
    /// The saved share must hold on the final, longer layout.
    @Test func followsSummaryThenFullTextThenStructuredBlocks() {
        var plan = ReaderRestorePlan()
        plan.load(savedProgress: 0.5)
        #expect(plan.target(for: layout(content: 1000)) == 100)   // summary
        #expect(plan.target(for: layout(content: 5000)) == 2100)  // full text
        #expect(plan.target(for: layout(content: 5400)) == 2300)  // blocks + images
    }

    @Test func userScrollEndsAutomaticRestoring() {
        var plan = ReaderRestorePlan()
        plan.load(savedProgress: 0.5)
        _ = plan.target(for: layout(content: 1000))
        plan.userDidTakeOver()
        #expect(plan.target(for: layout(content: 5000)) == nil)
        #expect(plan.phase == .idle)
    }

    @Test func userScrollBeforeAnyLayoutAlsoCancels() {
        var plan = ReaderRestorePlan()
        plan.load(savedProgress: 0.4)
        plan.userDidTakeOver()
        #expect(plan.target(for: layout(content: 5000)) == nil)
    }
}
