import Testing
import Foundation
@testable import Wave

struct DailyDigestComposerTests {

    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func candidate(
        feed: UUID?,
        minutesAgo: Double,
        hasImage: Bool = true
    ) -> DailyDigestCandidate {
        DailyDigestCandidate(
            id: UUID(),
            feedID: feed,
            publishedAt: base.addingTimeInterval(-minutesAgo * 60),
            hasImage: hasImage
        )
    }

    // MARK: - Selection

    @Test func prolificFeedDoesNotCrowdOutOthers() {
        let loud = UUID()
        let quiet = UUID()
        let loudArticles = (0..<10).map { candidate(feed: loud, minutesAgo: Double($0)) }
        let quietArticle = candidate(feed: quiet, minutesAgo: 600)

        let selected = DailyDigestComposer.select(loudArticles + [quietArticle], limit: 4)

        #expect(selected.count == 4)
        #expect(selected.contains(quietArticle))
        // Newest overall opens the edition; the quiet feed gets the second turn.
        #expect(selected[0] == loudArticles[0])
        #expect(selected[1] == quietArticle)
    }

    @Test func selectionRespectsLimitAndKeepsNewestPerFeed() {
        let feed = UUID()
        let articles = (0..<40).map { candidate(feed: feed, minutesAgo: Double($0)) }

        let selected = DailyDigestComposer.select(articles.shuffled())

        #expect(selected.count == DailyDigestComposer.maxArticles)
        #expect(selected == Array(articles.prefix(DailyDigestComposer.maxArticles)))
    }

    @Test func thinDayYieldsSmallEditionWithoutPadding() {
        let articles = (0..<3).map { candidate(feed: UUID(), minutesAgo: Double($0)) }
        let layout = DailyDigestComposer.compose(articles)
        #expect(layout.articleIDs.count == 3)
        #expect(Set(layout.articleIDs) == Set(articles.map(\.id)))
    }

    @Test func emptyInputYieldsEmptyLayout() {
        #expect(DailyDigestComposer.compose([]).isEmpty)
        #expect(DailyDigestComposer.select([candidate(feed: nil, minutesAgo: 1)], limit: 0).isEmpty)
    }

    // MARK: - Layout

    @Test func everyArticleIsPlacedExactlyOnce() {
        let feeds = (0..<5).map { _ in UUID() }
        let articles = (0..<24).map { candidate(feed: feeds[$0 % 5], minutesAgo: Double($0), hasImage: $0 % 3 != 0) }

        let layout = DailyDigestComposer.compose(articles)

        #expect(layout.articleIDs.count == 24)
        #expect(Set(layout.articleIDs).count == 24)
    }

    @Test func coverAndLargePlacesOnlyTakeImageStories() {
        let withImage = (0..<12).map { candidate(feed: UUID(), minutesAgo: Double($0)) }
        let withoutImage = (0..<4).map { candidate(feed: UUID(), minutesAgo: Double($0), hasImage: false) }
        let imageIDs = Set(withImage.map(\.id))
        let textIDs = Set(withoutImage.map(\.id))

        let layout = DailyDigestComposer.layout(for: withoutImage + withImage)

        #expect(layout.cover.map(imageIDs.contains) == true)
        #expect(layout.top.count == DailyDigestComposer.topStoryCount)
        #expect(layout.top.allSatisfy(imageIDs.contains))
        for block in layout.blocks {
            switch block {
            case .pictures(let ids):
                #expect(ids.count % 2 == 0)
                #expect(ids.allSatisfy(imageIDs.contains))
            case .feature(let lead, let list):
                #expect(imageIDs.contains(lead))
                #expect(list.allSatisfy(imageIDs.contains))
            case .briefs(let ids):
                #expect(Set(ids) == textIDs)
            }
        }
        // Text items follow the first picture block, not the end of the page.
        #expect(layout.blocks.count >= 2)
        if case .briefs = layout.blocks[1] {} else { Issue.record("briefs should be the second block") }
    }

    @Test func dayWithoutImagesFallsBackToTextOnlyPage() {
        let articles = (0..<6).map { candidate(feed: UUID(), minutesAgo: Double($0), hasImage: false) }

        let layout = DailyDigestComposer.layout(for: articles)

        #expect(layout.cover == nil)
        #expect(layout.top == Array(articles.prefix(3).map(\.id)))
        #expect(layout.blocks == [.briefs(Array(articles.suffix(3).map(\.id)))])
    }

    @Test func singleLeftoverImageBecomesFeatureInsteadOfLonelyGridCell() {
        // cover + 3 top + 1 leftover
        let articles = (0..<5).map { candidate(feed: UUID(), minutesAgo: Double($0)) }
        let layout = DailyDigestComposer.layout(for: articles)
        #expect(layout.blocks == [.feature(lead: articles[4].id, list: [])])
    }

    // MARK: - Pruning

    @Test func keepingDropsMissingArticlesAndPromotesFeatureLead() {
        let ids = (0..<8).map { _ in UUID() }
        let layout = DailyDigestLayout(
            cover: ids[0],
            top: [ids[1], ids[2]],
            blocks: [.pictures([ids[3]]), .feature(lead: ids[4], list: [ids[5], ids[6]]), .briefs([ids[7]])]
        )

        let pruned = layout.keeping([ids[1], ids[5], ids[6]])

        #expect(pruned.cover == nil)
        #expect(pruned.top == [ids[1]])
        #expect(pruned.blocks == [.feature(lead: ids[5], list: [ids[6]])])
    }

    // MARK: - Edition and source

    @Test func editionIsStaleAfterAFullWindow() {
        let edition = DailyDigestEdition(createdAt: base, source: .all, layout: .empty, sourceCount: 0)
        #expect(edition.isStale(now: base.addingTimeInterval(23 * 3600)) == false)
        #expect(edition.isStale(now: base.addingTimeInterval(24 * 3600)))
    }

    @Test func sourceFallsBackToAllWhenFolderIsGone() {
        let folder = UUID()
        #expect(DailyDigestSource.folder(folder).sanitized(folderIDsWithFeeds: [folder]) == .folder(folder))
        #expect(DailyDigestSource.folder(folder).sanitized(folderIDsWithFeeds: []) == .all)
        #expect(DailyDigestSource.all.sanitized(folderIDsWithFeeds: []) == .all)
    }

    @MainActor
    @Test func storeRoundTripsEditionAndSource() throws {
        let suiteName = "DailyDigestComposerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = DailyDigestStore(defaults: defaults)

        #expect(store.loadEdition() == nil)
        #expect(store.source == .all)

        let folder = UUID()
        let edition = DailyDigestEdition(
            createdAt: base,
            source: .folder(folder),
            layout: DailyDigestLayout(cover: UUID(), top: [UUID()], blocks: [.feature(lead: UUID(), list: [UUID()])]),
            sourceCount: 3
        )
        store.save(edition)
        store.source = .folder(folder)

        #expect(store.loadEdition() == edition)
        #expect(store.source == .folder(folder))

        store.source = .all
        #expect(store.source == .all)
    }
}
