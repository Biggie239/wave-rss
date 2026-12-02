import Testing
import Foundation
@testable import Wave

/// Tests for the conservative video-article detection used as the
/// switch between `ExtractionErrorView` and `VideoArticleFallbackView`.
/// False-positive avoidance is the priority — a wrong-positive would
/// route a real prose article away from the user's reader to Safari.
struct VideoArticleHeuristicTests {

    private let proseURL = URL(string: "https://example.com/news/foo")!

    // MARK: - Title signals (positive)

    @Test func titleBracketVideoMarkerMatches() {
        #expect(VideoArticleHeuristic.matchesTitle("Foldables are about to get weird. [Video]"))
        #expect(VideoArticleHeuristic.matchesTitle("Some article (Video)"))
    }

    @Test func titleWatchPrefixMatches() {
        #expect(VideoArticleHeuristic.matchesTitle("Watch: Apple unveils new iPad"))
        #expect(VideoArticleHeuristic.matchesTitle("Watch this: Behind the scenes"))
    }

    @Test func titleEmojiMatches() {
        #expect(VideoArticleHeuristic.matchesTitle("🎥 Live demo"))
        #expect(VideoArticleHeuristic.matchesTitle("Hands on 📹"))
    }

    // MARK: - Title signals (negative)

    @Test func proseTitleDoesNotMatch() {
        #expect(VideoArticleHeuristic.matchesTitle("New iPhone announced") == false)
        #expect(VideoArticleHeuristic.matchesTitle("Why I switched back to Pixel") == false)
    }

    @Test func titleContainingWordVideoButNotMarkerDoesNotMatch() {
        // Conservative: "Video editor" is not a video marker.
        #expect(VideoArticleHeuristic.matchesTitle("Video editor app review") == false)
    }

    // MARK: - URL signals

    @Test func youTubeHostMatches() {
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://youtube.com/watch?v=abc")!))
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://www.youtube.com/watch?v=abc")!))
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://youtu.be/abc")!))
    }

    @Test func vimeoHostMatches() {
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://vimeo.com/123456")!))
    }

    @Test func videoPathFragmentMatches() {
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://news.example.com/video/clip-1")!))
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://news.example.com/videos/clip-2")!))
    }

    @Test func proseURLDoesNotMatch() {
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://example.com/2026/05/news")!) == false)
        #expect(VideoArticleHeuristic.matchesURL(URL(string: "https://example.com/")!) == false)
    }

    // MARK: - ContentBlock signals

    @Test func videoBlockMatches() {
        let blocks: [ContentBlock] = [
            .video(url: URL(string: "https://example.com/clip.mp4")!, posterURL: nil)
        ]
        #expect(VideoArticleHeuristic.hasVideoBlock(blocks))
    }

    @Test func youTubeEmbedBlockMatches() {
        let blocks: [ContentBlock] = [
            .embed(html: "<iframe src=\"https://www.youtube.com/embed/abc\"></iframe>", estimatedHeight: 200)
        ]
        #expect(VideoArticleHeuristic.hasVideoBlock(blocks))
    }

    @Test func nonVideoEmbedBlockDoesNotMatch() {
        let blocks: [ContentBlock] = [
            .embed(html: "<iframe src=\"https://example.com/widget\"></iframe>", estimatedHeight: 200)
        ]
        #expect(VideoArticleHeuristic.hasVideoBlock(blocks) == false)
    }

    // MARK: - End-to-end

    @Test func endToEndPositiveCases() {
        #expect(VideoArticleHeuristic.isLikelyVideo(
            title: "Hands-on review [Video]",
            url: proseURL,
            contentBlocks: []
        ))
        #expect(VideoArticleHeuristic.isLikelyVideo(
            title: "Plain title",
            url: URL(string: "https://news.example.com/video/foo")!,
            contentBlocks: []
        ))
    }

    @Test func endToEndNegativeCase() {
        #expect(VideoArticleHeuristic.isLikelyVideo(
            title: "How to install macOS Sequoia",
            url: URL(string: "https://example.com/mac/sequoia-install")!,
            contentBlocks: [.paragraph(AttributedString("plain prose"))]
        ) == false)
    }
}
