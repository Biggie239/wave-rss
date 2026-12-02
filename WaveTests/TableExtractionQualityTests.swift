import Testing
import Foundation
@testable import Wave

@MainActor
struct TableExtractionQualityTests {

    @Test func extractBestResultRejectsSingleColumnPromoTable() {
        let html = """
        <html><body>
        <article class="article-body">
            <h1>Apple testet neue Oberflächen</h1>
            <p>Apple testet mehrere Interface-Richtungen intern. Die Entwürfe unterscheiden sich bei Materialität, Transparenz und Navigationsgewichtung deutlich voneinander und dienen derzeit nur dem internen Vergleich.</p>
            <table class="related-posts">
                <tr><td><a href="/a">Booking.com: Datenpanne betrifft Buchungsinformationen</a></td></tr>
                <tr><td><a href="/b">Yoink: Screenshots einfach erstellen</a></td></tr>
                <tr><td><a href="/c">Roborock und Matter: Workaround fuer iOS Fehler</a></td></tr>
                <tr><td><a href="/d">PeekX: Quick-Look-Turbo fuer Ordner unter macOS</a></td></tr>
            </table>
            <p>Eine finale Richtung sei nicht entschieden. Die Varianten zeigen aber, dass Apple die visuelle Sprache weiter untersucht und dafür mehrere Prototypen parallel bewertet.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("Apple testet mehrere Interface-Richtungen intern"))
        #expect(result.content.contains("Eine finale Richtung sei nicht entschieden"))
        #expect(result.content.contains("Booking.com: Datenpanne") == false)
        #expect(result.contentBlocks.contains {
                if case .table = $0 {
                    return true
                }
                return false
            } == false)
    }

    @Test func extractBestResultRejectsTwoColumnPromoTableWithoutHeaders() {
        let html = """
        <html><body>
        <article class="post-content">
            <h1>Basic Thinking testet neue Tools</h1>
            <p>Der Artikel beschreibt mehrere Experimente mit Produktivitäts-Tools und ordnet ein, welche Ansätze für kleine Teams kurzfristig sinnvoll sind. Die Bewertung beruht auf internen Tests und ersten Nutzerreaktionen.</p>
            <table class="related-box">
                <tr><td><a href="/a">Canva</a></td><td><a href="/b">Figma</a></td></tr>
                <tr><td><a href="/c">Notion</a></td><td><a href="/d">Airtable</a></td></tr>
                <tr><td><a href="/e">Slack</a></td><td><a href="/f">Teams</a></td></tr>
                <tr><td><a href="/g">Asana</a></td><td><a href="/h">Linear</a></td></tr>
            </table>
            <p>Im Ergebnis zeigt sich, dass nicht das einzelne Tool entscheidend ist, sondern die Stringenz im Team-Setup. Gerade bei kleinen Workflows sind weniger Übergaben oft wichtiger als der Funktionsumfang.</p>
        </article>
        </body></html>
        """

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        #expect(result.content.contains("Der Artikel beschreibt mehrere Experimente"))
        #expect(result.content.contains("Im Ergebnis zeigt sich"))
        #expect(result.content.contains("Canva") == false)
        #expect(result.contentBlocks.contains {
                if case .table = $0 {
                    return true
                }
                return false
            } == false)
    }

    @Test(.enabled(if: RealFeedFixtures.areAvailable, RealFeedFixtures.skipReason)) func extractBestResultRejectsPromoTableFromBasicThinkingRealFixture() throws {
        let spec = try RealFeedBenchmarkCorpus.fixture(named: "basicthinking-vodafone-business-internet.html")
        let html = try RealFeedBenchmarkCorpus.html(for: spec.fixtureFileName)

        let extractor = ArticleExtractor()
        let result = extractor.extractBestResult(from: html)

        for phrase in spec.requiredPhrases {
            #expect(normalized(result.content).contains(normalized(phrase)))
        }
        for phrase in spec.forbiddenPhrases {
            #expect(result.content.localizedCaseInsensitiveContains(phrase) == false)
        }
        #expect(result.contentBlocks.contains {
                if case .table = $0 {
                    return true
                }
                return false
            } == false)
    }

    private func normalized(_ text: String) -> String {
        ArticleExtractor.decodeHTMLEntities(text)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}
