import Testing
import CoreGraphics
@testable import Wave

/// B-040: on short screens the fifth category was hidden with no hint.
struct CategoryGridLayoutTests {
    @Test func shortViewportUsesCompactCards() {
        // iPhone SE: about 300 pt between the header and the switch.
        #expect(CategoryGridLayout.usesCompactCards(viewportHeight: 300))
        #expect(CategoryGridLayout.usesCompactCards(viewportHeight: 340))
    }

    @Test func viewportWithRoomForAPeekKeepsRegularCards() {
        #expect(!CategoryGridLayout.usesCompactCards(viewportHeight: 364))
        #expect(!CategoryGridLayout.usesCompactCards(viewportHeight: 520))
    }

    @Test func unmeasuredViewportKeepsRegularCards() {
        #expect(!CategoryGridLayout.usesCompactCards(viewportHeight: 0))
    }
}
