import Testing
import Foundation
@testable import Wave

/// Counters read from the compiled catalog, so a missing plural variant shows up as "1 feeds".
struct CounterPluralLocalizationTests {

    struct Case: Sendable, CustomTestStringConvertible {
        let locale: String
        let key: String
        let arguments: [Int]
        let expected: String

        var testDescription: String { "\(locale): \(expected)" }
    }

    @Test(arguments: [
        Case(locale: "de", key: "%lld Feeds", arguments: [1], expected: "1 Feed"),
        Case(locale: "de", key: "%lld Feeds", arguments: [2], expected: "2 Feeds"),
        Case(locale: "de", key: "%lld Feeds erfolgreich aktualisiert", arguments: [1], expected: "1 Feed erfolgreich aktualisiert"),
        Case(locale: "de", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 1], expected: "1/1 Feed aktualisiert"),
        Case(locale: "de", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 2], expected: "1/2 Feeds aktualisiert"),
        Case(locale: "en", key: "%lld Artikel", arguments: [1], expected: "1 article"),
        Case(locale: "en", key: "%lld Artikel", arguments: [2], expected: "2 articles"),
        Case(locale: "en", key: "%lld Feeds", arguments: [1], expected: "1 feed"),
        Case(locale: "en", key: "%lld Filter aktiv", arguments: [1], expected: "1 filter active"),
        Case(locale: "en", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 1], expected: "1/1 feed updated"),
        Case(locale: "en", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 2], expected: "1/2 feeds updated"),
        Case(locale: "en", key: "Importiere %lld von %lld Feeds...", arguments: [1, 1], expected: "Importing 1 of 1 feed..."),
        Case(locale: "es", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 1], expected: "1/1 feed actualizado"),
        Case(locale: "es", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 2], expected: "1/2 feeds actualizados"),
        Case(locale: "fr", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 1], expected: "1/1 flux actualisé"),
        Case(locale: "fr", key: "%lld/%lld Feeds aktualisiert", arguments: [1, 2], expected: "1/2 flux actualisés")
    ])
    func counterUsesCorrectPluralForm(_ testCase: Case) throws {
        let path = try #require(Bundle.main.path(forResource: testCase.locale, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let format = bundle.localizedString(forKey: testCase.key, value: nil, table: nil)

        let rendered = String(
            format: format,
            locale: Locale(identifier: testCase.locale),
            arguments: testCase.arguments.map { $0 as CVarArg }
        )

        #expect(rendered == testCase.expected)
    }
}
