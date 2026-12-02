import Testing
import Foundation
@testable import Wave

/// Covers the locale-aware quoting used by the intent dialogs.
///
/// Before this existed, every intent dialog wrapped article and feed titles in
/// German „…“ regardless of the resolved app language, which leaked German
/// typography into the English, Spanish, and French copy.
///
/// Note on the `fallbackOpen`/`fallbackClose` path: ICU supplies “…” for every
/// identifier it does not recognise (including "" and "zxx"), so there is no
/// constructible `Locale` with nil delimiters to assert against. The fallback
/// stays as defensive cover for the optional API and is deliberately untested.
@Suite(.tags(.intents))
@MainActor
struct LocalizedQuotesTests {

    // MARK: - Per-language delimiters

    @Test(arguments: [
        ("de", "Titel", "\u{201E}Titel\u{201C}"),
        ("en", "Title", "\u{201C}Title\u{201D}"),
        ("es", "Título", "\u{201C}Título\u{201D}"),
        ("fr", "Titre", "\u{00AB}Titre\u{00BB}"),
    ])
    func usesTheQuotesOfTheLanguage(language: String, text: String, expected: String) {
        #expect(text.localizedQuoted(locale: Locale(identifier: language)) == expected)
    }

    // MARK: - Content preservation

    @Test func emptyStringStillGetsDelimiters() {
        let quoted = "".localizedQuoted(locale: Locale(identifier: "de"))

        #expect(quoted == "\u{201E}\u{201C}")
    }

    @Test func titleContentIsNotAltered() {
        let title = "Swift 6: Concurrency, „Sendable“ & mehr"

        let quoted = title.localizedQuoted(locale: Locale(identifier: "en"))

        #expect(quoted.contains(title))
    }

    // MARK: - Bundle locale

    @Test func bundleLocaleIsOneOfTheShippedLanguages() {
        let identifier = LocalizedQuotes.bundleLocale.identifier

        #expect(["de", "en", "es", "fr"].contains { identifier.hasPrefix($0) })
    }

    @Test func defaultParameterUsesBundleLocale() {
        let viaDefault = "Titel".localizedQuoted()
        let viaExplicit = "Titel".localizedQuoted(locale: LocalizedQuotes.bundleLocale)

        #expect(viaDefault == viaExplicit)
    }
}
