import Testing
import Foundation
@testable import Wave

@MainActor
struct PaywallDetectorTests {
    private let detector = PaywallDetector(
        domainAllowlist: PaywallDomainAllowlist(
            hard: ["ft.com", "wsj.com"],
            metered: ["nytimes.com", "spiegel.de"],
            sometimes: ["medium.com"]
        )
    )

    private let detectorWithoutAllowlist = PaywallDetector(
        domainAllowlist: PaywallDomainAllowlist(hard: [], metered: [], sometimes: [])
    )

    // MARK: - Free baseline

    @Test func freeArticleReturnsFree() {
        let html = """
        <html><body><article>
        <h1>Headline</h1>
        <p>This is a normal article body with several paragraphs of substantive content.</p>
        <p>It does not contain any paywall markers, subscribe phrases, or restricted access metadata.</p>
        <p>Plain reading material that any visitor can access without an account or payment.</p>
        </article></body></html>
        """
        #expect(detector.detect(in: html) == .free)
    }

    // MARK: - Layer 1 — JSON-LD

    @Test func jSONLDIsAccessibleForFreeFalseTriggersHard() {
        let html = """
        <html><head>
        <script type="application/ld+json">
        {"@context":"https://schema.org","@type":"NewsArticle","isAccessibleForFree":false,"headline":"X"}
        </script>
        </head><body><article><p>Body</p></article></body></html>
        """
        let status = detector.detect(in: html)
        #expect(status == .hard(reason: .jsonLDIsAccessibleForFree))
    }

    @Test func jSONLDIsAccessibleForFreeTrueDoesNotTrigger() {
        let html = """
        <html><head>
        <script type="application/ld+json">{"isAccessibleForFree":true}</script>
        </head><body><article><p>Free body that is long enough to pass other checks easily.</p></article></body></html>
        """
        #expect(detector.detect(in: html) == .free)
    }

    // MARK: - Layer 2 — DOM selectors

    @Test(arguments: [
        ("tp-modal", PaywallReason.piano),
        ("zephr-regwall", PaywallReason.zephr),
        ("paywall-blocker", PaywallReason.genericPaywallSelector),
    ])
    func paywallSelectorTriggersHard(className: String, reason: PaywallReason) {
        let html = "<html><body><div class=\"\(className)\"></div><article><p>Teaser</p></article></body></html>"
        #expect(detector.detect(in: html) == .hard(reason: reason))
    }

    @Test func dataPaywallAttributeTriggersHardGeneric() {
        let html = "<html><body><section data-paywall=\"true\"><p>Teaser</p></section></body></html>"
        #expect(detector.detect(in: html) == .hard(reason: .genericPaywallSelector))
    }

    // MARK: - Layer 3 — Phrase regex

    @Test func englishSubscribePhraseAtBodyEndTriggersSoft() {
        // Phase 7b: phrase match alone is now .soft — a legit article
        // discussing paywalls shouldn't get blocked just because the
        // phrase regex matches inside the analysis.
        let body = String(repeating: "<p>Lots of preceding article content. </p>", count: 30)
        let html = """
        <html><body><article>
        \(body)
        <p>Subscribe now to continue reading.</p>
        </article></body></html>
        """
        #expect(detector.detect(in: html) == .soft(reason: .phraseMatch))
    }

    @Test func germanWeiterlesenAtBodyEndTriggersSoft() {
        let body = String(repeating: "<p>Vorangehender Artikelinhalt. </p>", count: 30)
        let html = """
        <html><body><article>
        \(body)
        <p>Zum Weiterlesen anmelden bei SPIEGEL+.</p>
        </article></body></html>
        """
        #expect(detector.detect(in: html) == .soft(reason: .phraseMatch))
    }

    @Test func phraseMatchPlusJSONLDStillResolvesToJSONLDHard() {
        // When a strong signal AND the phrase both fire, the hard
        // classification still wins (JSON-LD beats phrase in priority).
        let body = String(repeating: "<p>Lead-in. </p>", count: 30)
        let html = """
        <html><head>
        <script type="application/ld+json">{"isAccessibleForFree":false}</script>
        </head><body><article>
        \(body)
        <p>Subscribe now to continue reading.</p>
        </article></body></html>
        """
        #expect(detector.detect(in: html) == .hard(reason: .jsonLDIsAccessibleForFree))
    }

    @Test func inlineUseOfPhraseInLongArticleDoesNotTrigger() {
        // Article ABOUT paywalls quotes "subscribe to continue" near the
        // top — the last 25% of body must NOT match the phrase.
        let body = String(repeating: "<p>Substantive content not about subscribing or anything paywall related. </p>", count: 60)
        let html = """
        <html><body><article>
        <p>Paywalls often say "Subscribe now to continue reading" but that's not what we're discussing here.</p>
        \(body)
        </article></body></html>
        """
        #expect(detector.detect(in: html) == .free)
    }

    // MARK: - Layer 5 — Meta tags

    @Test func articleContentTierLockedTriggersHard() {
        let html = """
        <html><head>
        <meta name="article:content_tier" content="locked">
        </head><body><article><p>Body</p></article></body></html>
        """
        #expect(detector.detect(in: html) == .hard(reason: .metaContentTier))
    }

    @Test func dCSextContentAccessPaidTriggersHard() {
        let html = """
        <html><head>
        <meta name="DCSext.contentaccess" content="paid">
        </head><body><p>Body</p></body></html>
        """
        #expect(detector.detect(in: html) == .hard(reason: .metaContentTier))
    }

    // MARK: - Layer 6 — Domain allowlist

    @Test func hardAllowlistDomainTriggersHard() {
        let html = "<html><body><p>Some FT body.</p></body></html>"
        let url = URL(string: "https://www.ft.com/content/some-article")
        #expect(detector.detect(in: html, sourceURL: url) == .hard(reason: .domainAllowlistHard))
    }

    @Test func meteredAllowlistDomainTriggersSoft() {
        let html = "<html><body><p>Some NYT body.</p></body></html>"
        let url = URL(string: "https://www.nytimes.com/2026/05/01/world/x.html")
        #expect(detector.detect(in: html, sourceURL: url) == .soft(reason: .domainAllowlistMetered))
    }

    @Test func unknownDomainStaysFree() {
        let html = "<html><body><p>Some indie blog post.</p></body></html>"
        let url = URL(string: "https://indie.example.com/post-1")
        #expect(detector.detect(in: html, sourceURL: url) == .free)
    }

    @Test func subdomainMatchesAllowlistEntry() {
        let html = "<html><body><p>m.ft.com mobile body.</p></body></html>"
        let url = URL(string: "https://m.ft.com/content/abc")
        #expect(detector.detect(in: html, sourceURL: url) == .hard(reason: .domainAllowlistHard))
    }

    // MARK: - Layer 7 — RSS teaser shape

    @Test func rSSTeaserSameContentAndShortTriggersSoft() {
        let html = "<html><body><p>Body that doesn't trigger other layers.</p></body></html>"
        let teaser = "<p>Short identical teaser body.</p>"
        let status = detectorWithoutAllowlist.detect(
            in: html,
            feedContentEncoded: teaser,
            feedSummary: teaser
        )
        #expect(status == .soft(reason: .rssTeaser))
    }

    @Test func rSSTeaserDifferentContentDoesNotTrigger() {
        let html = "<html><body><p>Body.</p></body></html>"
        let status = detectorWithoutAllowlist.detect(
            in: html,
            feedContentEncoded: "<p>Full body content here.</p>",
            feedSummary: "<p>Short different teaser.</p>"
        )
        #expect(status == .free)
    }

    @Test func rSSTeaserLongContentDoesNotTrigger() {
        let html = "<html><body><p>Body.</p></body></html>"
        let longShared = String(repeating: "<p>Long shared content. </p>", count: 50)
        let status = detectorWithoutAllowlist.detect(
            in: html,
            feedContentEncoded: longShared,
            feedSummary: longShared
        )
        #expect(status == .free)
    }

    // MARK: - Layer priority

    @Test func jSONLDBeatsDomainAllowlist() {
        // FT (hard allowlist) declares isAccessibleForFree:false anyway —
        // the more specific structured-data signal wins so the reason
        // attribution is accurate.
        let html = """
        <html><head>
        <script type="application/ld+json">{"isAccessibleForFree":false}</script>
        </head><body><p>Body</p></body></html>
        """
        let url = URL(string: "https://www.ft.com/x")
        #expect(detector.detect(in: html, sourceURL: url) == .hard(reason: .jsonLDIsAccessibleForFree))
    }
}

// MARK: - Allowlist tests

@MainActor
struct PaywallDomainAllowlistTests {
    private let allowlist = PaywallDomainAllowlist(
        hard: ["ft.com"],
        metered: ["nytimes.com"],
        sometimes: ["medium.com"]
    )

    @Test func exactHostMatchesHard() {
        #expect(allowlist.isHard("ft.com"))
    }

    @Test func subdomainMatchesHard() {
        #expect(allowlist.isHard("www.ft.com"))
        #expect(allowlist.isHard("m.ft.com"))
    }

    @Test func unrelatedDomainDoesNotMatchHard() {
        #expect(allowlist.isHard("draftkings.com") == false)
        #expect(allowlist.isHard("ftx.com") == false)
    }

    @Test func meteredAndSometimesCategories() {
        #expect(allowlist.isMetered("www.nytimes.com"))
        #expect(allowlist.isSometimes("medium.com"))
        #expect(allowlist.isHard("nytimes.com") == false)
    }

    @Test func bundledAllowlistLoadsKnownDomains() {
        // The bundled JSON ships with the documented set; the test is
        // permissive about its exact contents (curation may evolve) but
        // pins a couple of canonical entries.
        let bundled = PaywallDomainAllowlist.bundled
        #expect(bundled.isHard("ft.com"))
        #expect(bundled.isMetered("nytimes.com"))
    }
}
