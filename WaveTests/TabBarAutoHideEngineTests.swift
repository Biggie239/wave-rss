import Testing
import Foundation
@testable import Wave

@MainActor
struct TabBarAutoHideEngineTests {

    @Test func hideAfterCrossingDownwardThreshold() {
        var engine = TabBarAutoHideEngine(hideThreshold: 15, showThreshold: 10, minimumDelta: 0.75)

        #expect(engine.nextAction(oldOffset: 20, newOffset: 26, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.nextAction(oldOffset: 26, newOffset: 32, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.nextAction(oldOffset: 32, newOffset: 38, autoHideEnabled: true, isVisible: true) == .hide)
        #expect(engine.accumulatedDelta == 0)
    }

    @Test func hideAfterCrossingUpwardThresholdWhenVisible() {
        var engine = TabBarAutoHideEngine(hideThreshold: 15, showThreshold: 10, minimumDelta: 0.75)

        #expect(engine.nextAction(oldOffset: 30, newOffset: 24, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.nextAction(oldOffset: 24, newOffset: 18, autoHideEnabled: true, isVisible: true) == .hide)
        #expect(engine.accumulatedDelta == 0)
    }

    @Test func ignoresTinyDeltaNoise() {
        var engine = TabBarAutoHideEngine(minimumDelta: 0.75)

        #expect(engine.nextAction(oldOffset: 10, newOffset: 10.5, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == 0)
    }

    @Test func directionChangeResetsAccumulation() {
        var engine = TabBarAutoHideEngine(hideThreshold: 15, showThreshold: 10, minimumDelta: 0.75)

        #expect(engine.nextAction(oldOffset: 20, newOffset: 28, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == 8)

        #expect(engine.nextAction(oldOffset: 28, newOffset: 24, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == -4)
    }

    @Test func disabledAutoHideForcesShowWhenHidden() {
        var engine = TabBarAutoHideEngine()

        #expect(engine.nextAction(oldOffset: 0, newOffset: 20, autoHideEnabled: false, isVisible: false) == .show)
    }

    @Test func disabledAutoHideKeepsVisibleState() {
        var engine = TabBarAutoHideEngine()

        #expect(engine.nextAction(oldOffset: 0, newOffset: 20, autoHideEnabled: false, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == 0)
    }

    @Test func upwardScrollDoesNotShowWhenHiddenOutsideTopZone() {
        var engine = TabBarAutoHideEngine(topVisibleOffset: 6)

        #expect(engine.nextAction(oldOffset: 40, newOffset: 30, autoHideEnabled: true, isVisible: false) == .none)
        #expect(engine.nextAction(oldOffset: 30, newOffset: 20, autoHideEnabled: true, isVisible: false) == .none)
        #expect(engine.accumulatedDelta == -20)
    }

    @Test func topZoneStillForcesShowWhenHidden() {
        var engine = TabBarAutoHideEngine(topVisibleOffset: 6)

        #expect(engine.nextAction(oldOffset: 30, newOffset: 10, autoHideEnabled: true, isVisible: false) == .none)
        #expect(engine.nextAction(oldOffset: 10, newOffset: 5, autoHideEnabled: true, isVisible: false) == .show)
        #expect(engine.accumulatedDelta == 0)
    }

    @Test func topZoneUsesNewSmallerOffset() {
        var engine = TabBarAutoHideEngine(topVisibleOffset: 6)

        #expect(engine.nextAction(oldOffset: 20, newOffset: 7, autoHideEnabled: true, isVisible: false) == .none)
        #expect(engine.nextAction(oldOffset: 7, newOffset: 6, autoHideEnabled: true, isVisible: false) == .show)
        #expect(engine.accumulatedDelta == 0)
    }

    @Test func topZoneDoesNotHideWhenVisible() {
        var engine = TabBarAutoHideEngine(topVisibleOffset: 6)

        #expect(engine.nextAction(oldOffset: 4, newOffset: 5, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == 0)
    }

    @Test func topZoneResetsAccumulationBeforeLeavingTop() {
        var engine = TabBarAutoHideEngine(hideThreshold: 15, showThreshold: 10, minimumDelta: 0.75, topVisibleOffset: 6)

        #expect(engine.nextAction(oldOffset: 20, newOffset: 28, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == 8)

        #expect(engine.nextAction(oldOffset: 28, newOffset: 5, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == 0)

        #expect(engine.nextAction(oldOffset: 5, newOffset: 11, autoHideEnabled: true, isVisible: true) == .none)
        #expect(engine.accumulatedDelta == 6)
    }

    @Test func negativeOffsetBounceStillForcesShow() {
        var engine = TabBarAutoHideEngine(topVisibleOffset: 6)

        #expect(engine.nextAction(oldOffset: 3, newOffset: -6, autoHideEnabled: true, isVisible: false) == .show)
        #expect(engine.accumulatedDelta == 0)
    }
}
