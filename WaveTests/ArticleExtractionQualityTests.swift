import Testing
import Foundation
@testable import Wave

@MainActor
struct ArticleExtractionQualityTests {

    @Test func extractBestResultKeepsStructuredBlocksEvenWhenConfidenceIsLow() {
        let html = """
        <html><body>
        <article class="article-body">
            <ul>
                <li>Xbox Series X - 1 TB with revised pricing and bundled controller for the spring sale</li>
                <li>Xbox Series X console 1 TB in a refurbished variant with lower monthly cost</li>
                <li>Xbox Series S - 512 GB with an extra game and discounted shipping</li>
                <li>Xbox Wireless Headset with USB-C charging and updated compatibility notes</li>
            </ul>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.isEmpty == false)
        #expect(result.contentBlocks.isEmpty == false)
        #expect(result.confidenceReport?.tier == .low)
    }

    @Test func extractBestResultRemovesShareAndActionClusters() {
        let html = """
        <html><body>
        <article class="article-body">
            <h1>HSV geht beim VfB Stuttgart unter</h1>
            <p>Der HSV verlor in Stuttgart deutlich und wirkte ueber weite Strecken ueberfordert. Der Spielverlauf kippte frueh nach einem individuellen Fehler und die Gastgeber kontrollierten danach Tempo und Raeume.</p>
            <div class="share-tools">
                <ul>
                    <li>Teilen</li>
                    <li>Drucken</li>
                    <li>Link kopieren</li>
                    <li>Weitere Optionen zum Teilen</li>
                </ul>
            </div>
            <p>Nach der Pause fehlte dem HSV die Struktur fuer eine Aufholjagd. Stuttgart blieb im Pressing klarer und verwaltete den Vorsprung ohne groessere Probleme bis zum Schlusspfiff.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.error == .none)
        #expect(result.content.contains("Der HSV verlor in Stuttgart deutlich"))
        #expect(result.content.contains("Nach der Pause fehlte dem HSV"))
        #expect(result.content.contains("Weitere Optionen zum Teilen") == false)

        let blockText = result.contentBlocks.map(Self.plainText).joined(separator: " ")
        #expect(blockText.contains("Teilen") == false)
        #expect(blockText.contains("Link kopieren") == false)
        #expect(blockText.contains("Weitere Optionen zum Teilen") == false)
    }

    @Test func extractBestResultPrefersArticleOverListHeavyContainer() {
        let html = """
        <html><body>
        <main>
            <section class="content teaser-rail">
                <ul>
                    <li><a href="/a">Booking.com: Datenpanne betrifft Buchungsinformationen, PINs geaendert</a></li>
                    <li><a href="/b">Yoink: Screenshots einfach erstellen unter Windows</a></li>
                    <li><a href="/c">Roborock und Matter: Workaround fuer iOS Fehler</a></li>
                    <li><a href="/d">PeekX: Quick-Look-Turbo fuer Ordner unter macOS</a></li>
                    <li><a href="/e">Yahoo Mail trimmt den Speicher</a></li>
                </ul>
            </section>
            <article class="post-content">
                <h1>Bericht zu Apple Glass zeigt mehrere Designs in der Testphase</h1>
                <p>Apple experimentiert nach Angaben des Berichts mit mehreren Glas Oberflaechen fuer kommende Interfaces. Die Entwuerfe unterscheiden sich vor allem bei Transparenz, Lichtkanten und der Gewichtung von Navigationselementen.</p>
                <p>Demnach dienen die Varianten vor allem internen Vergleichstests. Eine finale Richtung sei noch nicht entschieden, die Untersuchungen zeigten aber klar, dass Apple an der visuellen Sprache weiterarbeitet.</p>
            </article>
        </main>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("Apple experimentiert nach Angaben des Berichts"))
        #expect(result.content.contains("Eine finale Richtung sei noch nicht entschieden"))
        #expect(result.content.contains("Booking.com: Datenpanne") == false)
        #expect(result.content.contains("Yoink: Screenshots") == false)
    }

    @Test func extractBestResultTreatsChromeHeavyPaywallAsPaywall() {
        let html = """
        <html><body>
        <div class="paywall-banner">Subscribe to read this article</div>
        <article class="article-shell">
            <div class="jump-links">
                <p>Jump to: Watch FREE Watch from anywhere Watch in US Watch in UK Watch in Australia</p>
            </div>
            <div class="social-share-list">
                <p>Facebook X Whatsapp Reddit Pinterest Flipboard Threads Email Share this article</p>
            </div>
            <div class="newsletter-signup-form">
                <p>Join the conversation Follow us Add us as a preferred source on Google Subscribe to our newsletter</p>
            </div>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.error == .paywall)
        #expect(result.content.isEmpty)
        #expect(result.contentBlocks.isEmpty)
    }

    @Test func extractBestResultRemovesTrailingFollowAndPromoLinks() {
        let html = """
        <html><body>
        <article class="post-content">
            <h1>Pixel Fold leak points to smaller hinge changes</h1>
            <p>Google is reportedly testing a refined hinge design for a future foldable. The new prototype is said to reduce display tension and simplify internal cable routing without changing the overall form factor dramatically.</p>
            <p>Engineers are apparently balancing durability and weight reduction, which is why the hinge work has continued across several internal revisions rather than moving directly into a final enclosure.</p>
            <div class="post-footer">
                <p>FTC: We use affiliate links.</p>
                <p>Check out 9to5Google on YouTube.</p>
                <p>Add 9to5Google to your Google News feed.</p>
            </div>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("Google is reportedly testing a refined hinge design"))
        #expect(result.content.contains("Check out 9to5Google on YouTube") == false)
        #expect(result.content.contains("Add 9to5Google to your Google News feed") == false)
    }

    @Test func extractBestResultRemovesAffiliateAndCommunityFooter() {
        let html = """
        <html><body>
        <article class="article-body">
            <h1>Neue HomeKit-App erweitert Szenensteuerung</h1>
            <p>Die neue App bündelt Szenen, Favoriten und Automationen in einer kompakteren Oberfläche. Besonders in größeren Haushalten soll die Navigation dadurch deutlich schneller werden.</p>
            <p>Im Alltag hilft vor allem die neue Raumansicht, weil Lampen, Sensoren und Schalter direkter erreichbar sind. Die Entwickler wollen in den nächsten Wochen weitere Kurzbefehle nachreichen.</p>
            <div class="post-footer author-box affiliate-box">
                <p>Hinweis: Dieser Beitrag enthält Affiliate-Links.</p>
                <h2>Beispielblog als WhatsApp-Kanal</h2>
                <ul>
                    <li><a href="/comments">Kommentar schreiben zu HomeKit-App erweitert Szenensteuerung</a></li>
                    <li><a href="/whatsapp">Beispielblog auf WhatsApp</a></li>
                    <li><a href="/telegram">Beispielblog auf Telegram</a></li>
                </ul>
                <p>Ich schreibe seit Jahren ueber smarte Heimtechnik und kompakte Geraete fuer den Alltag.</p>
            </div>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("Die neue App bündelt Szenen"))
        #expect(result.content.contains("Im Alltag hilft vor allem die neue Raumansicht"))
        #expect(result.content.contains("Artikel enthält Affiliate-Links") == false)
        #expect(result.content.contains("WhatsApp-Kanal") == false)
        #expect(result.content.contains("Kommentar schreiben") == false)

        let blockText = result.contentBlocks.map(Self.plainText).joined(separator: " ")
        #expect(blockText.contains("Affiliate-Links") == false)
        #expect(blockText.contains("WhatsApp-Kanal") == false)
        #expect(blockText.contains("Kommentar schreiben") == false)
    }

    @Test func extractBestResultRemovesTrailingRelatedLinkListWithoutExplicitPromoText() {
        let html = """
        <html><body>
        <article class="post-content">
            <h1>Android Auto testet neue Oberfläche</h1>
            <p>Google arbeitet intern an einer kompakteren Informationsdichte für Android Auto. Erste Änderungen betreffen vor allem die Mediensteuerung und die Platzierung von Benachrichtigungen auf kleineren Displays.</p>
            <p>Im Ergebnis sollen Navigation, Musik und eingehende Nachrichten gleichzeitig lesbarer bleiben. Die Anpassungen sind Teil eines größeren Redesigns, das Google schrittweise serverseitig verteilt.</p>
            <ul>
                <li><a href="/a">Pixel 10 gets new camera shortcut</a></li>
                <li><a href="/b">Nest Hub update improves sleep sensing</a></li>
                <li><a href="/c">Wear OS redesign shows refreshed settings app</a></li>
            </ul>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("Google arbeitet intern an einer kompakteren Informationsdichte"))
        #expect(result.content.contains("Im Ergebnis sollen Navigation, Musik und eingehende Nachrichten"))
        #expect(result.content.contains("Pixel 10 gets new camera shortcut") == false)
        #expect(result.content.contains("Nest Hub update improves sleep sensing") == false)

        let blockText = result.contentBlocks.map(Self.plainText).joined(separator: " ")
        #expect(blockText.contains("Pixel 10 gets new camera shortcut") == false)
    }

    @Test(.enabled(if: RealFeedFixtures.areAvailable, RealFeedFixtures.skipReason)) func extractBestResultRemoves9to5GooglePreferredSourceFooterFromRealFixture() throws {
        try assertRealFixtureExtraction(named: "9to5google-back-button-hijacking.html")
    }

    @Test(.enabled(if: RealFeedFixtures.areAvailable, RealFeedFixtures.skipReason)) func extractBestResultRemoves9to5MacPreferredSourceFooterFromRealFixture() throws {
        try assertRealFixtureExtraction(named: "9to5mac-apple-japan-spring-campaign.html")
    }

    @Test(.enabled(if: RealFeedFixtures.areAvailable, RealFeedFixtures.skipReason)) func extractBestResultRemovesAppgefahrenAffiliateFooterFromRealFixture() throws {
        try assertRealFixtureExtraction(named: "appgefahren-nuki-keypad-2.html")
    }

    private func assertRealFixtureExtraction(named fileName: String) throws {
        let spec = try RealFeedBenchmarkCorpus.fixture(named: fileName)
        let fixture = try RealFeedBenchmarkCorpus.html(for: fileName)
        let extractor = ArticleExtractor()

        let result = extractor.extractBestResult(from: fixture)
        let normalizedContent = normalized(result.content)
        let blockText = result.contentBlocks.map(Self.plainText).joined(separator: " ")

        for phrase in spec.requiredPhrases {
            #expect(normalizedContent.contains(normalized(phrase)))
        }
        for phrase in spec.forbiddenPhrases + (spec.extraForbiddenPhrases ?? []) {
            #expect(result.content.localizedCaseInsensitiveContains(phrase) == false)
            #expect(blockText.localizedCaseInsensitiveContains(phrase) == false)
        }
    }

    @Test func extractBestResultRemovesRepeatedInlinePromoBlocks() {
        let html = """
        <html><body>
        <article class="article-body">
            <p>A regional rail operator announced a schedule update with a focus on reliability and shorter transfer times for daily commuters.</p>
            <h2>Meet your next investor</h2>
            <p>Your next round. Your next hire. Register now to save up to 250 euros.</p>
            <h2>Meet your next investor</h2>
            <p>Your next round. Your next hire. Register now to save up to 250 euros.</p>
            <p>The operator says the new timetable is meant to make cross-town connections easier to plan without requiring passengers to wait through long layovers.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("A regional rail operator announced a schedule update"))
        #expect(result.content.contains("cross-town connections easier to plan"))
        #expect(result.content.localizedCaseInsensitiveContains("Meet your next investor") == false)
        #expect(result.content.localizedCaseInsensitiveContains("Register now to save up to 250 euros") == false)

        let blockText = result.contentBlocks.map(Self.plainText).joined(separator: " ")
        #expect(blockText.localizedCaseInsensitiveContains("Meet your next investor") == false)
        #expect(blockText.localizedCaseInsensitiveContains("Register now to save up to 250 euros") == false)
    }

    @Test func extractBestResultPrunesEmbeddedDigestChromeFromCollapsedParagraph() {
        let html = """
        <html><body>
        <article class="article-body">
            <p>New desktop assistants are testing whether readers want local tools to sort notes, archive clippings, and organize daily reading lists automatically. The underlying workflow is beginning to feel dependable, but it is still unclear how many people will adopt it or keep it turned on. Posts from this author will be added to your daily email digest and your homepage feed. Posts from this topic will be added to your daily email digest and your homepage feed. Posts from this topic will be added to your daily email digest and your homepage feed.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("New desktop assistants are testing"))
        #expect(result.content.contains("keep it turned on"))
        #expect(result.content.localizedCaseInsensitiveContains("daily email digest") == false)
        #expect(result.content.localizedCaseInsensitiveContains("homepage feed") == false)
        #expect(result.content.localizedCaseInsensitiveContains("Posts from this author") == false)

        let blockText = result.contentBlocks.map(Self.plainText).joined(separator: " ")
        #expect(blockText.contains("New desktop assistants are testing"))
        #expect(blockText.localizedCaseInsensitiveContains("daily email digest") == false)
        #expect(blockText.localizedCaseInsensitiveContains("homepage feed") == false)
    }

    private func snippetMessage(for result: ArticleExtractor.ArticleExtractionResult) -> String {
        let snippet = result.content
            .replacingOccurrences(of: "\n", with: " ")
            .prefix(400)
        return "Extracted snippet: \(snippet)"
    }

    private func normalized(_ text: String) -> String {
        ArticleExtractor.decodeHTMLEntities(text)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func plainText(_ block: ContentBlock) -> String {
        switch block {
        case .paragraph(let text), .blockquote(let text):
            return String(text.characters)
        case .heading(_, let text):
            return String(text.characters)
        case .bulletList(let items), .numberedList(let items):
            return items.map { String($0.characters) }.joined(separator: " ")
        case .image(_, let caption):
            return caption ?? ""
        case .codeBlock(let code):
            return code
        case .table(let headers, let rows):
            return headers.joined(separator: " ") + " " + rows.flatMap { $0 }.joined(separator: " ")
        case .embed(let html, _):
            return html
        case .video(let url, _):
            return url.absoluteString
        case .horizontalRule:
            return ""
        }
    }
}
