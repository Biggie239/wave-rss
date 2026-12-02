import Foundation
@testable import Wave

struct ArticleExtractionBenchmarkCase {
    let name: String
    let html: String
    let requiredPhrases: [String]
    let forbiddenPhrases: [String]
    let expectedImageCount: Int?
    let expectsTable: Bool?
}

struct ArticleExtractionBenchmarkResult {
    let textContent: String
    let contentHTML: String?
    let errorDescription: String?
}

struct ArticleExtractionBenchmarkEvaluation {
    let name: String
    let score: Int
    let maxScore: Int
    let failures: [String]
}

enum ArticleExtractionBenchmarkCorpus {
    static let cases: [ArticleExtractionBenchmarkCase] = [
        ArticleExtractionBenchmarkCase(
            name: "9to5Google Trailing Promo",
            html: """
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
            """,
            requiredPhrases: [
                "Google is reportedly testing a refined hinge design",
                "Engineers are apparently balancing durability"
            ],
            forbiddenPhrases: [
                "Check out 9to5Google on YouTube",
                "Add 9to5Google to your Google News feed"
            ],
            expectedImageCount: nil,
            expectsTable: false
        ),
        ArticleExtractionBenchmarkCase(
            name: "9to5Mac Trailing Promo",
            html: """
            <html><body>
            <article class="post-content">
                <h1>Apple Frames update adds new shortcuts</h1>
                <p>Apple Frames has gained a faster workflow for creating polished device mockups on the Mac. The update focuses on reducing manual export steps and making the command-line flow easier to integrate into automation.</p>
                <p>The latest version also improves preset handling and makes it simpler to reuse frames across projects. The changes are aimed primarily at developers and content creators who publish screenshots regularly.</p>
                <p>Follow Alex: Threads, Bluesky, Instagram, and Mastodon.</p>
                <div class="post-footer">
                    <p>Add ExampleMac as a preferred source on Google</p>
                    <p>Add ExampleMac as a preferred source on Google</p>
                </div>
            </article>
            </body></html>
            """,
            requiredPhrases: [
                "Apple Frames has gained a faster workflow",
                "The latest version also improves preset handling"
            ],
            forbiddenPhrases: [
                "Add ExampleMac as a preferred source on Google",
                "Follow Alex:"
            ],
            expectedImageCount: nil,
            expectsTable: false
        ),
        ArticleExtractionBenchmarkCase(
            name: "The Verge Footer Follow Block",
            html: """
            <html><body>
            <article class="duet--article--article-body-component">
                <h1>Apple updates its pro workflow tools</h1>
                <p>Apple is rolling out an update to its professional workflow tooling with a stronger focus on developer automation. The release tightens command-line support and reduces several repetitive export steps.</p>
                <p>The company is also refining how presets are reused across projects, which should make recurring publishing tasks easier to automate. The broader goal appears to be a more predictable pipeline for teams shipping visual assets.</p>
                <p>Follow Mia Sato: Threads, Bluesky, Instagram, and Mastodon.</p>
                <div class="duet--article--related-list">
                    <ul>
                        <li><a href="/a">The Verge guide to the latest iPhones</a></li>
                        <li><a href="/b">Everything announced at Apple this week</a></li>
                        <li><a href="/c">How creators automate screenshot workflows</a></li>
                    </ul>
                </div>
            </article>
            </body></html>
            """,
            requiredPhrases: [
                "Apple is rolling out an update to its professional workflow tooling",
                "The company is also refining how presets are reused"
            ],
            forbiddenPhrases: [
                "Follow Mia Sato:",
                "The Verge guide to the latest iPhones",
                "Everything announced at Apple this week"
            ],
            expectedImageCount: nil,
            expectsTable: false
        ),
        ArticleExtractionBenchmarkCase(
            name: "Tagesschau Duplicate Hero",
            html: """
            <html><body>
            <article class="article-body">
                <h1>Bundesregierung berät über neue Maßnahmen</h1>
                <p>Die Bundesregierung berät in Berlin über ein neues Maßnahmenpaket. Im Mittelpunkt stehen mehrere kurzfristige Schritte, die noch in dieser Woche auf den Weg gebracht werden sollen.</p>
                <img src="https://www.tagesschau.de/image/article-123~_v-gross16x9.jpg" alt="Titelbild">
                <p>Aus Regierungskreisen hieß es, dass die Abstimmung zwischen den Ressorts bereits weit fortgeschritten sei. Eine Entscheidung werde bis zum Wochenende erwartet.</p>
            </article>
            </body></html>
            """,
            requiredPhrases: [
                "Die Bundesregierung berät in Berlin",
                "Aus Regierungskreisen hieß es"
            ],
            forbiddenPhrases: [],
            expectedImageCount: 1,
            expectsTable: false
        ),
        ArticleExtractionBenchmarkCase(
            name: "Basic Thinking Promo Table",
            html: """
            <html><body>
            <article class="post-content">
                <h1>Basic Thinking testet neue Tools</h1>
                <p>Der Artikel beschreibt mehrere Experimente mit Produktivitäts-Tools und ordnet ein, welche Ansätze für kleine Teams kurzfristig sinnvoll sind. Die Bewertung beruht auf internen Tests und ersten Nutzerreaktionen.</p>
                <table class="related-box">
                    <tr><td><a href="/a">Canva</a></td><td><a href="/b">Figma</a></td></tr>
                    <tr><td><a href="/c">Notion</a></td><td><a href="/d">Airtable</a></td></tr>
                    <tr><td><a href="/e">Slack</a></td><td><a href="/f">Teams</a></td></tr>
                </table>
                <p>Im Ergebnis zeigt sich, dass nicht das einzelne Tool entscheidend ist, sondern die Stringenz im Team-Setup. Gerade bei kleinen Workflows sind weniger Übergaben oft wichtiger als der Funktionsumfang.</p>
            </article>
            </body></html>
            """,
            requiredPhrases: [
                "Der Artikel beschreibt mehrere Experimente",
                "Im Ergebnis zeigt sich"
            ],
            forbiddenPhrases: [
                "Canva", "Figma", "Notion", "Airtable"
            ],
            expectedImageCount: nil,
            expectsTable: false
        ),
        ArticleExtractionBenchmarkCase(
            name: "Appgefahren Footer Dump",
            html: """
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
                </div>
            </article>
            </body></html>
            """,
            requiredPhrases: [
                "Die neue App bündelt Szenen",
                "Im Alltag hilft vor allem die Raumansicht"
            ],
            forbiddenPhrases: [
                "Affiliate-Links", "WhatsApp-Kanal", "Kommentar schreiben"
            ],
            expectedImageCount: nil,
            expectsTable: false
        )
    ]
}

enum ArticleExtractionBenchmarkScorer {
    static func evaluate(
        _ result: ArticleExtractionBenchmarkResult,
        against benchmarkCase: ArticleExtractionBenchmarkCase
    ) -> ArticleExtractionBenchmarkEvaluation {
        let rawText = result.textContent
        let rawHTML = result.contentHTML ?? ""
        let normalizedText = normalizedBenchmarkText(rawText)
        let normalizedHTML = normalizedBenchmarkText(rawHTML)

        var score = 0
        var failures: [String] = []

        if benchmarkCase.requiredPhrases.allSatisfy({ normalizedText.contains(normalizedBenchmarkText($0)) }) {
            score += 1
        } else {
            failures.append("missing-required-content")
        }

        if benchmarkCase.forbiddenPhrases.allSatisfy({
            let normalizedPhrase = normalizedBenchmarkText($0)
            return !normalizedText.contains(normalizedPhrase) &&
                !normalizedHTML.contains(normalizedPhrase)
        }) {
            score += 1
        } else {
            failures.append("chrome-leakage")
        }

        if let expectedImageCount = benchmarkCase.expectedImageCount {
            if approximateTagCount("img", in: normalizedHTML) == expectedImageCount {
                score += 1
            } else {
                failures.append("image-count")
            }
        }

        if let expectsTable = benchmarkCase.expectsTable {
            if (approximateTagCount("table", in: normalizedHTML) > 0) == expectsTable {
                score += 1
            } else {
                failures.append("table-classification")
            }
        }

        let maxScore = 2 + (benchmarkCase.expectedImageCount != nil ? 1 : 0) + (benchmarkCase.expectsTable != nil ? 1 : 0)
        return ArticleExtractionBenchmarkEvaluation(
            name: benchmarkCase.name,
            score: score,
            maxScore: maxScore,
            failures: failures
        )
    }

    static func totalScore(_ evaluations: [ArticleExtractionBenchmarkEvaluation]) -> (score: Int, max: Int) {
        (
            evaluations.reduce(0) { $0 + $1.score },
            evaluations.reduce(0) { $0 + $1.maxScore }
        )
    }

    private static func approximateTagCount(_ tagName: String, in html: String) -> Int {
        html
            .lowercased()
            .components(separatedBy: "<\(tagName)")
            .count - 1
    }

    private static func normalizedBenchmarkText(_ text: String) -> String {
        ArticleExtractor.decodeHTMLEntities(text)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "[“”„‟]", with: "\"", options: .regularExpression)
            .replacingOccurrences(of: "[’‘´`]", with: "'", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}
