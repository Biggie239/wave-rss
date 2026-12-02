import SwiftUI
import UIKit

/// Readable line length for the Reader text column (B-083).
///
/// Comfortable reading needs about 45–75 characters per line. Body text
/// averages roughly half an em per character, so a column of 34 em holds
/// about 68 characters at any font size. On a phone the column is narrower
/// than this anyway; on iPad, in wide windows and on the unfolded iPhone
/// Duo the column stops growing and is centered instead of running to
/// 100 characters and more.
nonisolated enum ReaderMeasure {
    /// Column width in em (multiples of the effective body font size).
    static let columnEms: CGFloat = 34

    /// Maximum width of the text column for the effective body font size
    /// (Reader size setting × Dynamic Type).
    static func maxColumnWidth(effectiveFontSize: CGFloat) -> CGFloat {
        effectiveFontSize * columnEms
    }

    /// The Reader's column limit for its size setting at a Dynamic Type
    /// size — the same scaling the body text uses (`scaledBodyFont`).
    @MainActor
    static func maxColumnWidth(readerFontSize: Double, dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        let effectiveFontSize = ReaderFontFamily.scaledPointSize(
            CGFloat(readerFontSize),
            compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        )
        return maxColumnWidth(effectiveFontSize: effectiveFontSize)
    }
}
