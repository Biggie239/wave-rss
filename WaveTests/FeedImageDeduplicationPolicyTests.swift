import Testing
import Foundation
@testable import Wave

struct FeedImageDeduplicationPolicyTests {

    @Test func treatsSameFilenameOnSameHostAsDuplicateHeroImage() {
        let heroURL = URL(string: "https://images.tagesschau.de/article/hero.jpg?size=960x540")!
        let bodyURL = URL(string: "https://images.tagesschau.de/article/hero.jpg?width=640")!

        #expect(FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroURL, bodyURL))
    }

    @Test func doesNotTreatDifferentImageFilenamesAsDuplicateHeroImage() {
        let heroURL = URL(string: "https://images.tagesschau.de/article/hero.jpg")!
        let bodyURL = URL(string: "https://images.tagesschau.de/article/gallery-2.jpg")!

        #expect(FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroURL, bodyURL) == false)
    }

    @Test func treatsTagesschauVariantSuffixAsDuplicateHeroImage() {
        let heroURL = URL(string: "https://www.tagesschau.de/image/article-123~_v-gross16x9.jpg")!
        let bodyURL = URL(string: "https://www.tagesschau.de/image/article-123~_v-videowebl.jpg")!

        #expect(FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroURL, bodyURL))
    }

    @Test func removesDuplicateHeroImageAfterTwoIntroParagraphs() {
        let heroURL = URL(string: "https://images.tagesschau.de/image/ac44cc17-882d-4c9d-99a8-58fce13e93f5/AAABnYgB5CI/AAABnSSvrFg/16x9-big/koalition-204.jpg?width=1280")!
        let duplicateBodyURL = URL(string: "https://images.tagesschau.de/image/ac44cc17-882d-4c9d-99a8-58fce13e93f5/AAABnYgB5CI/AAABnSSvgNE/16x9-1920/koalition-204.jpg")!
        let differentBodyURL = URL(string: "https://images.tagesschau.de/image/ac44cc17-882d-4c9d-99a8-58fce13e93f5/AAABnYgB5CI/AAABnSStdoM/4x3/koalition-204-detail.jpg?width=1280")!

        let blocks: [ContentBlock] = [
            .paragraph(AttributedString(String(repeating: "A", count: 120))),
            .paragraph(AttributedString(String(repeating: "B", count: 120))),
            .image(url: duplicateBodyURL, caption: nil),
            .paragraph(AttributedString(String(repeating: "C", count: 120))),
            .image(url: differentBodyURL, caption: nil)
        ]

        let deduplicated = FeedImageDeduplicationPolicy.removingDuplicateHeroImage(
            from: blocks,
            heroImageURL: heroURL
        )

        #expect(deduplicated.count == 4)
        #expect(deduplicated.contains {
            if case .image(let url, _) = $0 {
                return url == duplicateBodyURL
            }
            return false
        } == false)
        #expect(deduplicated.contains {
            if case .image(let url, _) = $0 {
                return url == differentBodyURL
            }
            return false
        })
    }

    @Test(.enabled(if: RealFeedFixtures.areAvailable, RealFeedFixtures.skipReason)) func removesDuplicateHeroImageFromRealTagesschauFixture() throws {
        let html = try realFeedHTML(named: "tagesschau-union-spd-energiepreise.html")
        let extractor = ArticleExtractor()

        let extractionResult = extractor.extractBestResult(from: html)
        let heroImageURL = try #require(extractor.extractHighResImage(from: html))

        let duplicateMatchesBefore = imageURLs(in: extractionResult.contentBlocks).filter {
            FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroImageURL, $0)
        }
        #expect(duplicateMatchesBefore.count == 1)

        let deduplicatedBlocks = FeedImageDeduplicationPolicy.removingDuplicateHeroImage(
            from: extractionResult.contentBlocks,
            heroImageURL: heroImageURL
        )
        let duplicateMatchesAfter = imageURLs(in: deduplicatedBlocks).filter {
            FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroImageURL, $0)
        }

        #expect(deduplicatedBlocks.count < extractionResult.contentBlocks.count)
        #expect(duplicateMatchesAfter.count == 0)
    }

    // MARK: - Phase 7c — Jetpack Photon CDN unwrap (9to5Mac duplicate hero)

    @Test func unwrapsPhotonCDNWhenComparingHeroAgainstBodyImage() {
        // 9to5Mac case: feed's media:thumbnail is the raw WordPress URL,
        // page body serves the same image through Jetpack Photon.
        // Different hosts → without Photon-unwrap dedup bails before
        // checking filenames.
        let heroURL = URL(string:
            "https://9to5mac.com/wp-content/uploads/sites/6/2026/05/apple-stock-q2-2026.jpg")!
        let bodyURL = URL(string:
            "https://i0.wp.com/9to5mac.com/wp-content/uploads/sites/6/2026/05/apple-stock-q2-2026.jpg?w=1024")!

        #expect(FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroURL, bodyURL))
    }

    @Test func unwrapsPhotonCDNInTheReverseDirection() {
        // Same image but the hero comes through Photon and the body
        // image is the raw WordPress URL. Symmetry matters because
        // og:image and feed thumbnails can both end up either side.
        let heroURL = URL(string:
            "https://i2.wp.com/9to5google.com/wp-content/uploads/sites/4/2026/05/pixel-10-pro.jpg")!
        let bodyURL = URL(string:
            "https://9to5google.com/wp-content/uploads/sites/4/2026/05/pixel-10-pro.jpg?resize=800,450")!

        #expect(FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroURL, bodyURL))
    }

    @Test func photonUnwrapDoesNotFalsePositiveAcrossDifferentImages() {
        let heroURL = URL(string:
            "https://9to5mac.com/wp-content/uploads/sites/6/2026/05/apple-stock-q2-2026.jpg")!
        let bodyURL = URL(string:
            "https://i0.wp.com/9to5mac.com/wp-content/uploads/sites/6/2026/05/iphone-17-render.jpg?w=1024")!

        #expect(FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroURL, bodyURL) == false)
    }

    @Test func photonUnwrapIgnoresNonPhotonWPSubdomains() {
        // `subdomain.wp.com` that isn't iN.wp.com — must NOT be treated
        // as a Photon proxy (Wordpress.com hosts user-content under
        // various wp.com subdomains and we shouldn't accidentally re-host
        // those URLs).
        let heroURL = URL(string:
            "https://9to5mac.com/wp-content/uploads/sites/6/2026/05/apple-stock-q2-2026.jpg")!
        let bodyURL = URL(string:
            "https://files.wp.com/9to5mac.com/wp-content/uploads/sites/6/2026/05/apple-stock-q2-2026.jpg")!

        #expect(FeedImageDeduplicationPolicy.isLikelyDuplicateHeroImage(heroURL, bodyURL) == false)
    }

    private func imageURLs(in blocks: [ContentBlock]) -> [URL] {
        blocks.compactMap { block in
            if case .image(let url, _) = block {
                return url
            }
            return nil
        }
    }

    private func realFeedHTML(named fileName: String) throws -> String {
        let fixturesDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealFeeds", isDirectory: true)
        let fileURL = fixturesDirectory.appendingPathComponent(fileName)
        return try String(contentsOf: fileURL, encoding: .utf8)
    }
}
