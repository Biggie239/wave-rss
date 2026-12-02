import Testing
import Foundation
@testable import Wave

@MainActor
struct ReaderBlockSpacingTests {

    @Test func paragraphSpacingScalesWithLargeReaderFont() {
        let spacing = ReaderBlockSpacing.spacingAfter(
            block: .paragraph(AttributedString("First paragraph")),
            nextBlock: .paragraph(AttributedString("Second paragraph")),
            density: .comfortable,
            fontSize: 32
        )

        #expect(spacing > ReaderDensity.comfortable.blockSpacing)
        #expect(abs((spacing) - (28.8)) < 0.01)
    }

    @Test func paragraphSpacingKeepsDefaultForNormalReaderFont() {
        let spacing = ReaderBlockSpacing.spacingAfter(
            block: .paragraph(AttributedString("First paragraph")),
            nextBlock: .paragraph(AttributedString("Second paragraph")),
            density: .comfortable,
            fontSize: 17
        )

        #expect(spacing == ReaderDensity.comfortable.blockSpacing)
    }
}
