import CoreGraphics
import SwiftUI
import Testing
@testable import Wave

/// B-083: readable line length in the Reader.
struct ReaderMeasureTests {
    /// The formula: at the usual ~0.5 em per character the column lands in
    /// the readable 45–75 range. (Real counts vary by font; the 1024 pt
    /// preview showed about 70 characters with the default font.)
    @Test(arguments: [CGFloat(14), 17, 22, 28])
    func formulaTargetsAReadableCharacterCount(fontSize: CGFloat) {
        let width = ReaderMeasure.maxColumnWidth(effectiveFontSize: fontSize)
        let characters = width / (fontSize * 0.5)
        #expect((45...75).contains(characters))
    }

    /// iPad portrait text column (~ 760 pt) at the default 17 pt is wider
    /// than the measure, so it gets capped; a phone column (~ 366 pt) is not.
    @Test func capsIPadButNotPhone() {
        let width = ReaderMeasure.maxColumnWidth(effectiveFontSize: 17)
        #expect(width < 760)
        #expect(width > 366)
    }

    @Test func growsWithTheFontSize() {
        #expect(ReaderMeasure.maxColumnWidth(effectiveFontSize: 24) > ReaderMeasure.maxColumnWidth(effectiveFontSize: 17))
    }

    /// The limit follows Dynamic Type like the body text does, so very large
    /// text gets a wider column instead of a cramped one.
    @MainActor
    @Test func followsDynamicType() {
        let standard = ReaderMeasure.maxColumnWidth(readerFontSize: 17, dynamicTypeSize: .large)
        let accessibility = ReaderMeasure.maxColumnWidth(readerFontSize: 17, dynamicTypeSize: .accessibility5)
        #expect(standard == ReaderMeasure.maxColumnWidth(effectiveFontSize: 17))
        #expect(accessibility > standard * 2)
    }

    @MainActor
    @Test func followsTheReaderSizeSetting() {
        #expect(ReaderMeasure.maxColumnWidth(readerFontSize: 22, dynamicTypeSize: .large)
            > ReaderMeasure.maxColumnWidth(readerFontSize: 17, dynamicTypeSize: .large))
    }
}
