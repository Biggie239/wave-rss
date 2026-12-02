import Testing
import Foundation
@testable import Wave

@MainActor
struct HTMLStripperEntityDecodingTests {

    // MARK: - Numeric character references — Beta-Round-2 #1 regression

    @Test func decodesDecimalNumericReferences() {
        // &#8217; → ' (right single quotation mark) — TheVerge title bug.
        #expect(HTMLStripper.decodeHTMLEntities("Apple&#8217;s iPhone revenue jumps to $57 billion") == "Apple\u{2019}s iPhone revenue jumps to $57 billion")
    }

    @Test func decodesMultipleDecimalReferencesInOneString() {
        #expect(HTMLStripper.decodeHTMLEntities("&#8220;Hello&#8221; &#8212; Alex said") == "\u{201C}Hello\u{201D} \u{2014} Alex said")
    }

    @Test func decodesHexNumericReferences() {
        // &#x2019; same code-point as &#8217; just hex.
        #expect(HTMLStripper.decodeHTMLEntities("Apple&#x2019;s news") == "Apple\u{2019}s news")
    }

    @Test func hexReferencesAreCaseInsensitive() {
        #expect(HTMLStripper.decodeHTMLEntities("&#X2019;") == "\u{2019}")
    }

    @Test func invalidNumericReferencesLeftIntact() {
        // Bogus codepoint (out of Unicode range) — the regex matches but
        // the scalar conversion fails so the original entity stays as-is.
        #expect(HTMLStripper.decodeHTMLEntities("&#999999999;") == "&#999999999;")
    }

    // MARK: - Extended named entities

    @Test func decodesPunctuationNamedEntities() {
        #expect(HTMLStripper.decodeHTMLEntities("&hellip;") == "\u{2026}")
        #expect(HTMLStripper.decodeHTMLEntities("&mdash;") == "\u{2014}")
        #expect(HTMLStripper.decodeHTMLEntities("&ndash;") == "\u{2013}")
        #expect(HTMLStripper.decodeHTMLEntities("&lsquo;text&rsquo;") == "\u{2018}text\u{2019}")
        #expect(HTMLStripper.decodeHTMLEntities("&ldquo;text&rdquo;") == "\u{201C}text\u{201D}")
    }

    @Test func decodesSymbolNamedEntities() {
        #expect(HTMLStripper.decodeHTMLEntities("&copy; 2026") == "© 2026")
        #expect(HTMLStripper.decodeHTMLEntities("&euro;42") == "€42")
        #expect(HTMLStripper.decodeHTMLEntities("&trade;") == "™")
    }

    // MARK: - Backward compatibility — pre-Phase-7 behaviour preserved

    @Test func stillDecodesLegacyNamedSet() {
        #expect(HTMLStripper.decodeHTMLEntities("Tom &amp; Jerry") == "Tom & Jerry")
        #expect(HTMLStripper.decodeHTMLEntities("&lt;tag&gt;") == "<tag>")
        #expect(HTMLStripper.decodeHTMLEntities("&quot;quoted&quot;") == "\"quoted\"")
        #expect(HTMLStripper.decodeHTMLEntities("don&#39;t") == "don't")
    }

    @Test func stillStripsHTMLAndDecodesEntitiesInOneCall() {
        // Combined HTML strip + entity decode end-to-end.
        let input = "<p>Apple&#8217;s iPhone &mdash; <strong>great</strong>!</p>"
        #expect(HTMLStripper.stripHTML(input) == "Apple\u{2019}s iPhone \u{2014} great!")
    }

    @Test func returnsEmptyForEmptyInput() {
        #expect(HTMLStripper.decodeHTMLEntities("") == "")
    }
}
