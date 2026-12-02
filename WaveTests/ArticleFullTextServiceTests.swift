import Testing
import Foundation
@testable import Wave

/// Unit tests for `ArticleFullTextService` — Phase 4 of FeedManager
/// modularisation. Focuses on the two `nonisolated static` pure
/// helpers (`shouldUpgradeImage`, `deduplicateHeroImage`) so the
/// heuristics that decide hero-image-upgrade and content-block dedup
/// are pinned with precise inputs.
///
/// The orchestration body of `extractFullContent(for:)` itself
/// would need a stubbed HTMLFetcher + ArticleExtractor — useful
/// end-to-end coverage but follows the same URLProtocol-mock
/// strategy noted on the previous Phase commits.
struct ArticleFullTextServiceTests {

    // MARK: - shouldUpgradeImage

    @Test func nilImageURLIsUpgradeable() {
        #expect(ArticleFullTextService.shouldUpgradeImage(nil))
    }

    @Test func fullSizeImageNotUpgradeable() {
        let url = URL(string: "https://cdn.example.com/articles/2026/05/hero.jpg")!
        #expect(ArticleFullTextService.shouldUpgradeImage(url) == false)
    }

    // `150x` and `200x` are the WordPress thumbnail sizes (`150x150`, `150x100`, …).
    @Test(arguments: [
        "https://cdn.example.com/articles/thumb-hero.jpg",
        "https://cdn.example.com/articles/thumbnail/hero.jpg",
        "https://cdn.example.com/hero-small.jpg",
        "https://cdn.example.com/wp-content/uploads/hero-150x150.jpg",
        "https://cdn.example.com/uploads/hero-200x300.jpg",
        "https://cdn.example.com/articles/preview/hero.jpg",
    ])
    func thumbnailURLIsUpgradeable(urlString: String) throws {
        let url = try #require(URL(string: urlString))
        #expect(ArticleFullTextService.shouldUpgradeImage(url))
    }

    @Test func caseInsensitive() {
        let url = URL(string: "https://CDN.example.com/Articles/THUMB-hero.jpg")!
        #expect(ArticleFullTextService.shouldUpgradeImage(url))
    }

    @Test func dimensionMarker800xIsNotUpgradeable() {
        // Only 150x and 200x are flagged. Larger dimension markers
        // are full-size and should be kept.
        let url = URL(string: "https://cdn.example.com/uploads/hero-800x600.jpg")!
        #expect(ArticleFullTextService.shouldUpgradeImage(url) == false)
    }

    // MARK: - deduplicateHeroImage forwarding

    @Test func deduplicateHeroImageWithNilHeroIsIdentity() {
        // Without a hero URL the policy can't dedupe; service must
        // forward unchanged.
        let blocks: [ContentBlock] = [
            .heading(level: 1, text: AttributedString("First")),
            .paragraph(AttributedString("Body"))
        ]
        let result = ArticleFullTextService.deduplicateHeroImage(in: blocks, heroImageURL: nil)
        #expect(result.count == blocks.count)
    }

    @Test func deduplicateRemovesLeadingHeroImageMatch() {
        let heroURL = URL(string: "https://cdn.example.com/hero.jpg")!
        let blocks: [ContentBlock] = [
            .image(url: heroURL, caption: "Hero"),
            .paragraph(AttributedString("Body text"))
        ]
        let result = ArticleFullTextService.deduplicateHeroImage(in: blocks, heroImageURL: heroURL)

        // Leading hero-image block was matched and dropped.
        #expect(result.count == 1)
        if case .paragraph(let text) = result.first {
            #expect(String(text.characters) == "Body text")
        } else {
            Issue.record("Expected paragraph block to remain after dedup")
        }
    }

    @Test func deduplicateLeavesNonMatchingImageAlone() {
        let heroURL = URL(string: "https://cdn.example.com/hero.jpg")!
        let otherImageURL = URL(string: "https://cdn.example.com/different.jpg")!
        let blocks: [ContentBlock] = [
            .image(url: otherImageURL, caption: "Other"),
            .paragraph(AttributedString("Body"))
        ]
        let result = ArticleFullTextService.deduplicateHeroImage(in: blocks, heroImageURL: heroURL)
        #expect(result.count == 2)
    }
}
