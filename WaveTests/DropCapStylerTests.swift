import Testing
import Foundation
import SwiftUI
@testable import Wave

@MainActor
struct DropCapStylerTests {

    // MARK: - leadingCharacterRange

    @Test func findsFirstAlphabeticCharacter() throws {
        let text = AttributedString("Lorem ipsum")
        let range = try #require(DropCapStyler.leadingCharacterRange(in: text))
        #expect(String(text[range].characters) == "L")
    }

    @Test func skipsLeadingWhitespace() throws {
        let text = AttributedString("   First word")
        let range = try #require(DropCapStyler.leadingCharacterRange(in: text))
        #expect(String(text[range].characters) == "F")
    }

    @Test func skipsLeadingNewlines() throws {
        let text = AttributedString("\n\nA new beginning")
        let range = try #require(DropCapStyler.leadingCharacterRange(in: text))
        #expect(String(text[range].characters) == "A")
    }

    @Test func returnsNilForEmptyString() {
        #expect(DropCapStyler.leadingCharacterRange(in: AttributedString("")) == nil)
    }

    @Test func returnsNilForWhitespaceOnly() {
        #expect(DropCapStyler.leadingCharacterRange(in: AttributedString("   \n\n  ")) == nil)
    }

    // MARK: - applied(to:baseFontSize:accentColor:)

    @Test func appliedSetsLargerFontAndAccentColorOnLeadingCharacter() throws {
        let original = AttributedString("Lorem ipsum")
        let styled = DropCapStyler.applied(to: original, baseFontSize: 17, accentColor: .red)

        let range = try #require(DropCapStyler.leadingCharacterRange(in: styled))
        let attributes = styled[range].runs.first?.attributes
        #expect(attributes?.font != nil)
        #expect(attributes?.foregroundColor == .red)
    }

    @Test func appliedReturnsOriginalWhenNoLeadingCharacter() {
        let original = AttributedString("   ")
        let styled = DropCapStyler.applied(to: original, baseFontSize: 17, accentColor: .blue)
        #expect(styled == original)
    }

    @Test func appliedDoesNotModifyTrailingCharacters() throws {
        let original = AttributedString("Lorem ipsum dolor sit amet")
        let styled = DropCapStyler.applied(to: original, baseFontSize: 17, accentColor: .red)

        // Find the position right after "L" — those characters must keep
        // their default attributes (no enlarged font, no accent colour).
        let chars = styled.characters
        let secondChar = chars.index(after: chars.startIndex)
        let secondRange = secondChar..<chars.index(after: secondChar)
        let attrs = styled[secondRange].runs.first?.attributes
        // The body text run keeps the default (nil) foreground colour.
        #expect(attrs?.foregroundColor == nil)
    }
}
