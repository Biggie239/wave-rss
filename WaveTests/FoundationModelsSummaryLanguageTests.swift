import Testing
import Foundation
@testable import Wave

struct FoundationModelsSummaryLanguageTests {

    @Test func germanLocaleMapsToGerman() {
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "de")) == "German")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "de_DE")) == "German")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "de_AT")) == "German")
    }

    @Test func englishLocaleMapsToEnglish() {
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "en")) == "English")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "en_US")) == "English")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "en_GB")) == "English")
    }

    @Test func frenchLocaleMapsToFrench() {
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "fr")) == "French")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "fr_FR")) == "French")
    }

    @Test func spanishLocaleMapsToSpanish() {
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "es")) == "Spanish")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "es_MX")) == "Spanish")
    }

    @Test func unknownLocaleFallsBackToGerman() {
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "ja")) == "German")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "zh_CN")) == "German")
        #expect(ArticleSummaryLanguage.languageName(for: Locale(identifier: "")) == "German")
    }
}
