import Testing
import Foundation
@testable import Wave

/// Fetches every recommended feed and reads it with Wave's own parser.
/// Needs the network, so it only runs on request:
///
///   WAVE_FEED_CATALOG_CHECK=1          run the check
///   WAVE_FEED_CATALOG_PATH=<file>      check this catalog file instead of
///                                      the one shipped in the app
///   WAVE_FEED_CATALOG_REPORT=<file>    write the report here
///
/// Run it before every release and for each candidate list (F-018).
@Suite(.tags(.feedCatalog))
@MainActor
struct FeedCatalogLiveCheckTests {
    private struct Category: Decodable {
        let name: String
        let feeds: [RecommendedFeed]
    }

    private struct Entry: Sendable {
        let category: String
        let title: String
        let urlString: String
    }

    private nonisolated static let environment = ProcessInfo.processInfo.environment
    private static let maxConcurrent = 6

    @Test(.enabled(if: environment["WAVE_FEED_CATALOG_CHECK"] == "1"))
    func everyRecommendedFeedIsAliveAndReadable() async throws {
        let entries = try loadEntries()
        try #require(!entries.isEmpty)
        let allURLStrings = entries.map(\.urlString)

        var problemsByIndex: [Int: [FeedCatalogHealth.Problem]] = [:]
        await withTaskGroup(of: (Int, [FeedCatalogHealth.Problem]).self) { group in
            var running = 0
            for (index, entry) in entries.enumerated() {
                if running >= Self.maxConcurrent, let done = await group.next() {
                    problemsByIndex[done.0] = done.1
                    running -= 1
                }
                group.addTask {
                    (index, await Self.check(entry, allURLStrings: allURLStrings))
                }
                running += 1
            }
            for await done in group {
                problemsByIndex[done.0] = done.1
            }
        }

        var lines: [String] = []
        var failing = 0
        for (index, entry) in entries.enumerated() {
            let problems = problemsByIndex[index] ?? []
            if !problems.isEmpty { failing += 1 }
            let verdict = problems.isEmpty ? "OK" : problems.map(\.description).joined(separator: "; ")
            lines.append("\(entry.category)\t\(entry.title)\t\(entry.urlString)\t\(verdict)")
        }
        let report = lines.joined(separator: "\n")
        print("[FeedCatalogCheck] \(entries.count) feeds, \(failing) with problems\n\(report)")
        if let path = Self.environment["WAVE_FEED_CATALOG_REPORT"] {
            try report.write(toFile: path, atomically: true, encoding: .utf8)
        }

        #expect(failing == 0, "\(failing) of \(entries.count) recommended feeds have problems")
    }

    private func loadEntries() throws -> [Entry] {
        if let path = Self.environment["WAVE_FEED_CATALOG_PATH"] {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            return try JSONDecoder().decode([Category].self, from: data).flatMap { category in
                category.feeds.map { Entry(category: category.name, title: $0.title, urlString: $0.url) }
            }
        }
        // Every shipped language, not only the one the simulator runs in.
        return FeedRecommendationService.catalogLanguages.flatMap { language in
            FeedRecommendationService.loadCatalog(language: language).flatMap { category in
                category.feeds.map { Entry(category: "\(language) \(category.name)", title: $0.title, urlString: $0.url) }
            }
        }
    }

    /// Same session and parser as subscribing in the app, without the
    /// autodiscovery fallback: a catalog entry has to be the feed itself.
    private nonisolated static func check(_ entry: Entry, allURLStrings: [String]) async -> [FeedCatalogHealth.Problem] {
        let addressProblems = FeedCatalogHealth.addressProblems(for: entry.urlString, allURLStrings: allURLStrings)
        guard !addressProblems.contains(.invalidURL), let url = URL(string: entry.urlString) else {
            return addressProblems
        }
        let fetchURL = FeedSubscriptionService.upgradedToHTTPS(url) ?? url

        let outcome: FeedCatalogHealth.Outcome
        do {
            let (data, response) = try await HTTPSEnforcingURLSession.shared.data(from: fetchURL)
            if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
                outcome = .httpStatus(status)
            } else if let feed = try? await RSSParser().parseOffMain(data: data, feedURL: fetchURL) {
                outcome = .parsed(feed)
            } else {
                outcome = .unreadable
            }
        } catch {
            outcome = .unreachable(error.localizedDescription)
        }
        return addressProblems + FeedCatalogHealth.contentProblems(for: outcome)
    }
}
