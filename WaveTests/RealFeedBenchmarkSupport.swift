import Foundation
import Testing
@testable import Wave

/// Die Original-Artikel unter `Fixtures/RealFeeds` stammen aus fremden Feeds und werden
/// nicht veröffentlicht (B-090). `scripts/export-public.sh` lässt sie im öffentlichen
/// Spiegel weg und legt dort die Marke `.public-export` an. Nur dann überspringen sich
/// die Tests, die diese Artikel brauchen. Im privaten Repo fehlt die Marke; fehlende
/// Fixtures werden dort weiterhin als Fehler sichtbar, statt still übersprungen zu werden.
nonisolated enum RealFeedFixtures {
    static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    static var isPublicExport: Bool {
        FileManager.default.fileExists(atPath: repositoryRoot.appendingPathComponent(".public-export").path)
    }

    static var areAvailable: Bool { !isPublicExport }

    static let skipReason: Comment = "Real-feed fixtures are not part of the public export."
}

struct RealFeedFixtureCase: Decodable {
    let name: String
    let publisher: String
    let articleURL: String
    let fixtureFileName: String
    let requiredPhrases: [String]
    let forbiddenPhrases: [String]
    let extraForbiddenPhrases: [String]?
    let expectedImageCount: Int?
    let expectsTable: Bool?
    let expectedContentMode: ReaderContentMode?

    private enum CodingKeys: String, CodingKey {
        case name
        case publisher
        case articleURL
        case fixtureFileName
        case requiredPhrases
        case forbiddenPhrases
        case extraForbiddenPhrases
        case expectedImageCount
        case expectsTable
        case expectedContentMode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        publisher = try container.decode(String.self, forKey: .publisher)
        articleURL = try container.decode(String.self, forKey: .articleURL)
        fixtureFileName = try container.decode(String.self, forKey: .fixtureFileName)
        requiredPhrases = try container.decode([String].self, forKey: .requiredPhrases)
        forbiddenPhrases = try container.decode([String].self, forKey: .forbiddenPhrases)
        extraForbiddenPhrases = try container.decodeIfPresent([String].self, forKey: .extraForbiddenPhrases)
        expectedImageCount = try container.decodeIfPresent(Int.self, forKey: .expectedImageCount)
        expectsTable = try container.decodeIfPresent(Bool.self, forKey: .expectsTable)

        if let rawMode = try container.decodeIfPresent(String.self, forKey: .expectedContentMode) {
            switch rawMode {
            case "structured":
                expectedContentMode = .structured
            case "plainText":
                expectedContentMode = .plainText
            case "previewOnly":
                expectedContentMode = .previewOnly
            default:
                throw DecodingError.dataCorruptedError(
                    forKey: .expectedContentMode,
                    in: container,
                    debugDescription: "Unknown expectedContentMode '\(rawMode)' for fixture '\(name)'"
                )
            }
        } else {
            expectedContentMode = nil
        }
    }
}

struct RealFeedFixtureCaseDecodingTests {
    @Test func rejectsUnknownExpectedContentMode() {
        let json = """
        {
          "name": "Broken Mode Fixture",
          "publisher": "Example",
          "articleURL": "https://example.com/post",
          "fixtureFileName": "example.html",
          "requiredPhrases": [],
          "forbiddenPhrases": [],
          "expectedContentMode": "structuredTypo"
        }
        """
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(RealFeedFixtureCase.self, from: Data(json.utf8))
        }
    }
}

enum RealFeedBenchmarkCorpus {
    enum CorpusError: Error {
        case unknownFixture(String)
    }

    private static var fixturesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealFeeds", isDirectory: true)
    }

    /// Loads the fixture definitions from `Fixtures/RealFeeds/corpus.json`,
    /// which stays private alongside the third-party HTML articles.
    static func loadFixtures() throws -> [RealFeedFixtureCase] {
        let corpusURL = fixturesDirectory.appendingPathComponent("corpus.json")
        let data = try Data(contentsOf: corpusURL)
        return try JSONDecoder().decode([RealFeedFixtureCase].self, from: data)
    }

    static func fixture(named fixtureFileName: String) throws -> RealFeedFixtureCase {
        guard let match = try loadFixtures().first(where: { $0.fixtureFileName == fixtureFileName }) else {
            throw CorpusError.unknownFixture(fixtureFileName)
        }
        return match
    }

    static func loadCases() throws -> [ArticleExtractionBenchmarkCase] {
        try loadFixtures().map { fixture in
            ArticleExtractionBenchmarkCase(
                name: fixture.name,
                html: try html(for: fixture.fixtureFileName),
                requiredPhrases: fixture.requiredPhrases,
                forbiddenPhrases: fixture.forbiddenPhrases,
                expectedImageCount: fixture.expectedImageCount,
                expectsTable: fixture.expectsTable
            )
        }
    }

    static func html(for fixtureFileName: String) throws -> String {
        let fileURL = fixturesDirectory.appendingPathComponent(fixtureFileName)
        return try String(contentsOf: fileURL, encoding: .utf8)
    }
}
