import Foundation

// MARK: - Locale-aware typographic quotes

/// Typographic quotation marks that follow the language the app's UI strings
/// resolve to.
///
/// Intent dialogs embed article and feed titles in quotes. Hard-coding German
/// „…“ would leak German typography into the English, Spanish, and French
/// dialog translations (en/es → “…”, fr → «…»), so the delimiters are read
/// from the locale instead.
///
/// **Why `Bundle.main.preferredLocalizations` and not `Locale.current`?**
/// The quotes have to match the *sentence* they sit in, and that sentence comes
/// from the string catalog — i.e. from the localization the bundle resolved.
/// `Locale.current` follows the region/language *settings*, which can differ
/// (German app language with a US region would otherwise mix „…“ into an
/// English sentence).
enum LocalizedQuotes {

    /// German opening quotation mark „ (U+201E, DOUBLE LOW-9 QUOTATION MARK).
    ///
    /// Used as the fallback for locales that expose no delimiters — Wave's
    /// source language is German, so falling back to it keeps the untranslated
    /// path visually correct.
    nonisolated static let fallbackOpen = "\u{201E}"
    /// German closing quotation mark “ (U+201C, LEFT DOUBLE QUOTATION MARK).
    nonisolated static let fallbackClose = "\u{201C}"

    /// The locale matching the localization the main bundle resolved.
    nonisolated static var bundleLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "de")
    }
}

extension String {
    /// Wraps the string in the quotation marks of `locale` — „self“ in German,
    /// “self” in English and Spanish, «self» in French.
    ///
    /// - Parameter locale: defaults to the localization the main bundle
    ///   resolved, so the quotes match the surrounding translated sentence.
    ///   Tests pass an explicit locale.
    nonisolated func localizedQuoted(locale: Locale = LocalizedQuotes.bundleLocale) -> String {
        let open = locale.quotationBeginDelimiter ?? LocalizedQuotes.fallbackOpen
        let close = locale.quotationEndDelimiter ?? LocalizedQuotes.fallbackClose
        return "\(open)\(self)\(close)"
    }
}
