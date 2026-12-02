import Testing
import Foundation
@testable import Wave

@MainActor
struct FeedFulltextAnalyzerTests {
    private let analyzer = FeedFulltextAnalyzer()

    // MARK: - Positive cases (looksFull → true)

    @Test func fullArticleHTMLPassesAllHeuristics() {
        let body = String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. ", count: 20)
        let html = """
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body)</p>
        <h2>Section</h2>
        <p>\(body)</p>
        <ul><li>One</li><li>Two</li></ul>
        """

        #expect(analyzer.looksFull(html))
    }

    @Test func realisticDaringFireballShapedHTMLPasses() {
        // Mimics a Daring Fireball post: multiple paragraphs, low link
        // density, no truncation marker, ≥1500 chars stripped.
        let html = """
        <p>The new MacBook Pro lineup leans further into Apple silicon's
        thermal headroom — the M4 Max chip, in particular, sustains
        peak performance under prolonged load in a way the M3 generation
        couldn't. Anandtech's testing showed a 34% improvement in
        sustained Geekbench scores after the 30-minute mark, and Geekerwan
        reproduced the result on a separate sample with the same fanless
        thermal floor that made the M-series compelling in the first place.</p>
        <p>That headroom matters most for video editors and developers
        running build servers locally. For most users, the difference
        from M3 Max to M4 Max is the difference between thermal
        throttling on a Wednesday and not noticing the chassis at all.
        For Final Cut Pro export of a 4K timeline that ran 12 minutes on
        the M3 Max, the M4 Max came in at 8 minutes 40 seconds — a
        meaningful improvement only if your week regularly includes
        export waits.</p>
        <p>I tested the 16-inch model with the 40-core GPU configuration
        for two weeks. The display is the standout — the new
        nano-texture option meaningfully reduces glare without the
        muddy effect older matte coatings had. Battery life under my
        usual mixed workload (Xcode + Safari + Mail + Slack) ran 14
        hours, comfortably beating Apple's claimed 11. Watching back-to-
        back HDR content over Wi-Fi pulled it down to 9 hours, still
        impressive for a panel pushing 1600 nits sustained.</p>
        <p>The starting price climbed $200 versus the M3 generation,
        which puts the entry-level 14-inch at $1,799. That's a lot for
        a laptop, but if you can amortize it over the four-to-five-year
        lifecycle these machines tend to have, the math works out
        cheaper than buying a new mid-range PC every two years and
        replacing the battery midway through. The bigger question is
        whether the M3 Max generation is the better value today —
        Apple still sells refurbished units at a meaningful discount.</p>
        """

        #expect(analyzer.looksFull(html))
    }

    // MARK: - Negative cases (looksFull → false)

    @Test func emptyStringFailsLength() {
        #expect(analyzer.looksFull("") == false)
    }

    @Test func shortTeaserFailsLength() {
        let html = "<p>This is a short teaser. The reader should follow the link to read the rest of the article on the publisher's site.</p>"
        #expect(analyzer.looksFull(html) == false)
    }

    @Test func singleParagraphFailsParagraphCount() {
        // 1500+ chars but in a single <p> — fails minParagraphCount check.
        let body = String(repeating: "Filler text. ", count: 200)
        let html = "<p>\(body)</p>"
        #expect(analyzer.looksFull(html) == false)
    }

    @Test func highLinkDensityFailsLinkDensityCheck() {
        // Long enough, multiple paragraphs, but ≥35% link text.
        let linkChunk = "<a href=\"x\">click here for more details on this topic</a>"
        let body = String(repeating: linkChunk, count: 50)
        let html = """
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body)</p>
        """
        #expect(analyzer.looksFull(html) == false)
    }

    @Test(arguments: ["[…]", "Read more on our site.", "weiterlesen"])
    func truncationMarkerFails(marker: String) {
        let body = String(repeating: "Lorem ipsum dolor sit amet. ", count: 60)
        let html = """
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body) \(marker)</p>
        """
        #expect(analyzer.looksFull(html) == false)
    }

    @Test func trailingEllipsisFails() {
        let body = String(repeating: "Lorem ipsum dolor sit amet. ", count: 60)
        let html = """
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body)</p>
        <p>\(body)…</p>
        """
        #expect(analyzer.looksFull(html) == false)
    }

    @Test func midTextEllipsisDoesNotFail() {
        // Stylistic ellipsis in the middle of a long article shouldn't
        // disqualify it — only trailing ellipsis means "cut here".
        let prefix = String(repeating: "Real article body. ", count: 80)
        let suffix = String(repeating: "More substance. ", count: 60)
        let html = """
        <p>\(prefix)</p>
        <p>The author paused for emphasis here … then continued the thought.</p>
        <p>\(suffix)</p>
        <p>\(suffix)</p>
        """
        #expect(analyzer.looksFull(html))
    }

    @Test func minimalTagCountFails() {
        // Long plain text without tag structure (some Atom feeds with
        // type="text" content do this) fails the tag-count gate even when
        // length looks adequate.
        let body = String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit. ", count: 40)
        let html = body
        #expect(analyzer.looksFull(html) == false)
    }
}
