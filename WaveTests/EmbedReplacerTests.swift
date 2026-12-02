import Testing
import Foundation
@testable import Wave

@MainActor
struct EmbedReplacerTests {

    // MARK: - YouTube extraction

    @Test func extractsYouTubeIDFromEmbedURL() {
        let html = "<iframe src=\"https://www.youtube.com/embed/dQw4w9WgXcQ\"></iframe>"
        #expect(EmbedReplacer.extractYouTubeVideoID(from: html) == "dQw4w9WgXcQ")
    }

    @Test func extractsYouTubeIDFromWatchURL() {
        let html = "<a href=\"https://youtube.com/watch?v=dQw4w9WgXcQ\">video</a>"
        #expect(EmbedReplacer.extractYouTubeVideoID(from: html) == "dQw4w9WgXcQ")
    }

    @Test func extractsYouTubeIDFromShortURL() {
        let html = "https://youtu.be/dQw4w9WgXcQ"
        #expect(EmbedReplacer.extractYouTubeVideoID(from: html) == "dQw4w9WgXcQ")
    }

    @Test func returnsNilForNonYouTubeContent() {
        let html = "<iframe src=\"https://example.com/embed\"></iframe>"
        #expect(EmbedReplacer.extractYouTubeVideoID(from: html) == nil)
    }

    // MARK: - Twitter / X extraction

    @Test func extractsTweetIDAndUsernameFromTwitterURL() {
        let html = "<blockquote><p>quoted</p><a href=\"https://twitter.com/jsnell/status/1234567890\">link</a></blockquote>"
        let result = EmbedReplacer.extractTweetID(from: html)
        #expect(result?.statusID == "1234567890")
        #expect(result?.username == "jsnell")
    }

    @Test func extractsTweetIDFromXDotComURL() {
        let html = "<a href=\"https://x.com/SomeUser/status/9876543210\">link</a>"
        let result = EmbedReplacer.extractTweetID(from: html)
        #expect(result?.statusID == "9876543210")
        #expect(result?.username == "SomeUser")
    }

    @Test func returnsNilForNonTwitterContent() {
        #expect(EmbedReplacer.extractTweetID(from: "<a href=\"https://mastodon.social/@user\">no</a>") == nil)
    }

    // MARK: - Twitter blockquote detection

    @Test func detectsTwitterTweetBlockquote() {
        let html = "<blockquote class=\"twitter-tweet\"><p>tweet text</p>&mdash; Author <a href=\"https://twitter.com/author/status/12345\">link</a></blockquote>"
        #expect(EmbedReplacer.isTwitterBlockquote(html))
    }

    @Test func ignoresUnrelatedBlockquoteWithTwitterClass() {
        // Class name twitter-* but no actual status link inside — must NOT
        // misclassify as a tweet embed.
        let html = "<blockquote class=\"twitter-tweet-style\"><p>just styled</p></blockquote>"
        #expect(EmbedReplacer.isTwitterBlockquote(html) == false)
    }

    @Test func regularBlockquoteIsNotTwitter() {
        #expect(EmbedReplacer.isTwitterBlockquote("<blockquote><p>regular quote</p></blockquote>") == false)
    }

    // MARK: - Vimeo extraction

    @Test func extractsVimeoIDFromPlayerURL() {
        let html = "<iframe src=\"https://player.vimeo.com/video/123456789\"></iframe>"
        #expect(EmbedReplacer.extractVimeoVideoID(from: html) == "123456789")
    }

    @Test func extractsVimeoIDFromCanonicalURL() {
        let html = "<a href=\"https://vimeo.com/987654321\">watch</a>"
        #expect(EmbedReplacer.extractVimeoVideoID(from: html) == "987654321")
    }

    @Test func returnsNilForNonVimeoContent() {
        #expect(EmbedReplacer.extractVimeoVideoID(from: "<iframe src=\"https://youtube.com/embed/abc\"></iframe>") == nil)
    }

    // MARK: - classify

    @Test func classifiesYouTubeEmbed() {
        let html = "<iframe src=\"https://youtube.com/embed/dQw4w9WgXcQ\"></iframe>"
        #expect(EmbedReplacer.classify(html) == .youtube(videoID: "dQw4w9WgXcQ"))
    }

    @Test func classifiesTweetEmbed() {
        let html = "<blockquote class=\"twitter-tweet\"><a href=\"https://x.com/user/status/12345\">x</a></blockquote>"
        #expect(EmbedReplacer.classify(html) == .tweet(statusID: "12345", username: "user"))
    }

    @Test func classifiesVimeoEmbed() {
        let html = "<iframe src=\"https://player.vimeo.com/video/123456789\"></iframe>"
        #expect(EmbedReplacer.classify(html) == .vimeo(videoID: "123456789"))
    }

    @Test func classifiesUnknownEmbedAsUnsupported() {
        let html = "<iframe src=\"https://codepen.io/example\"></iframe>"
        #expect(EmbedReplacer.classify(html) == .unsupported)
    }

    @Test func youTubeBeatsTweetWhenBothPatternsAppear() {
        // Quoted tweet that happens to link to a YT video — treat the
        // YT pattern as canonical because that's what the user wants to
        // play.
        let html = """
        <blockquote class="twitter-tweet">
          <p>Loved this — <a href="https://youtu.be/dQw4w9WgXcQ">video</a></p>
          &mdash; Author <a href="https://twitter.com/author/status/12345">link</a>
        </blockquote>
        """
        #expect(EmbedReplacer.classify(html) == .youtube(videoID: "dQw4w9WgXcQ"))
    }
}
