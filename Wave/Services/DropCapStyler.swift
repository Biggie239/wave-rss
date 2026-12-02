import SwiftUI

/// Applies a magazine-style drop-cap effect to the first character of an
/// `AttributedString` paragraph: enlarges the leading non-whitespace
/// glyph to ~3× body font size and tints it with the reading theme's
/// accent colour. SwiftUI flows the rest of the paragraph inline; the
/// extra line height around the big letter creates the visual weight
/// without needing a custom layout for true text-wraparound.
///
/// Pure helper — testable from XCTest, reused by `ContentBlockView`'s
/// paragraph case when the global drop-cap toggle is on AND the
/// paragraph is the first one in the article body.
enum DropCapStyler {

    /// Multiplier on the body font size for the drop-cap glyph.
    static let scaleFactor: CGFloat = 3.0

    /// Returns a new AttributedString with the leading non-whitespace
    /// character styled as a drop-cap. If the input has no styleable
    /// character (empty / whitespace-only) the original is returned
    /// unchanged.
    static func applied(
        to text: AttributedString,
        baseFontSize: CGFloat,
        accentColor: Color
    ) -> AttributedString {
        guard let dropCapRange = leadingCharacterRange(in: text) else {
            return text
        }
        var styled = text
        // Design size at default category — `scaledHeadingFont` applies Dynamic Type.
        styled[dropCapRange].font = ReaderFontFamily.newYork.scaledHeadingFont(
            size: baseFontSize * scaleFactor,
            relativeTo: .largeTitle
        )
        styled[dropCapRange].foregroundColor = accentColor
        return styled
    }

    /// Returns the range of the first non-whitespace character in the
    /// AttributedString, or nil when the string is empty / whitespace-
    /// only. Exposed so callers can also branch on whether a drop-cap
    /// would be applied without re-scanning.
    static func leadingCharacterRange(in text: AttributedString) -> Range<AttributedString.Index>? {
        let characters = text.characters
        var index = characters.startIndex
        while index < characters.endIndex {
            let character = characters[index]
            if !character.isWhitespace && !character.isNewline {
                let nextIndex = characters.index(after: index)
                return text.range(of: String(characters[index..<nextIndex]))
            }
            index = characters.index(after: index)
        }
        return nil
    }
}
