import Testing
import Foundation
@testable import Wave

@MainActor
struct CookieConsentDetectionTests {
    private let validator = ContentQualityValidator()

    // MARK: - Beta-Round-1 #1 regressions

    @Test func germanCookieBannerTextRegistersAsSuspicious() {
        // The exact text shape captured from the GWB beta screenshot —
        // before Phase 7 this rated 0/clean and got rendered as the
        // article body. Now it should accumulate ≥1 hit per phrase.
        let text = """
        Wir verwenden Technologien wie Cookies, um Geräteinformationen
        zu speichern und/oder darauf zuzugreifen. Wir tun dies, um das
        Browsing-Erlebnis zu verbessern und um (nicht) personalisierte
        Werbung anzuzeigen. Klicke unten, um zuzustimmen. Du kannst die
        Einwilligung verwalten oder die Cookie-Richtlinie öffnen.
        """
        #expect(validator.suspiciousTermHits(in: text) >= 3)
    }

    @Test func englishCookieBannerTextRegistersAsSuspicious() {
        let text = """
        We use cookies to enhance your experience on our website. By
        clicking accept you agree to our cookie policy. You can manage
        your preferences at any time.
        """
        #expect(validator.suspiciousTermHits(in: text) >= 3)
    }

    @Test func cookiePhrasesFlagBlockAsLikelyChromeText() {
        // ContentQualityValidator.isLikelyChromeText fires at ≥3 hits OR
        // ≥2 hits with text < 260 chars. Cookie banners satisfy both.
        let text = "Wir verwenden Cookies. Cookie-Richtlinie ansehen. Einwilligung verwalten."
        #expect(validator.isLikelyChromeText(text))
    }

    @Test func regularArticleAboutCookiesDoesNotFalsePositive() {
        // An article ABOUT Apple deprecating third-party cookies in
        // Safari shouldn't get over-flagged just because the word
        // "cookies" appears. Single non-banner mention.
        let text = """
        Apple has announced new Safari restrictions on third-party
        cookies that take effect with the next macOS release. The
        change continues a multi-year industry shift away from cross-
        site tracking, following similar moves by Mozilla and Brave.
        """
        #expect(validator.suspiciousTermHits(in: text) < 2)
    }
}
