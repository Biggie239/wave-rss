import Testing
import Foundation
@testable import Wave

/// Unit tests for `ArticleImageDiscovery` — Phase 1 of the audit's
/// recommended ArticleExtractor split. Pins the priority order
/// (og:image > twitter:image > largest srcset > first src) and the
/// width-descriptor srcset parser.
struct ArticleImageDiscoveryTests {

    // MARK: - extractHighResImage priority order

    @Test func prefersOpenGraphImage() {
        let html = """
        <html><head>
        <meta property="og:image" content="https://cdn.example.com/og-hero.jpg">
        <meta name="twitter:image" content="https://cdn.example.com/twitter-card.jpg">
        </head><body>
        <img src="https://cdn.example.com/inline.jpg" />
        </body></html>
        """
        let url = ArticleImageDiscovery.extractHighResImage(from: html)
        #expect(url?.absoluteString == "https://cdn.example.com/og-hero.jpg")
    }

    @Test func fallsBackToTwitterImageWhenNoOG() {
        let html = """
        <html><head>
        <meta name="twitter:image" content="https://cdn.example.com/twitter-card.jpg">
        </head><body>
        <img src="https://cdn.example.com/inline.jpg" />
        </body></html>
        """
        let url = ArticleImageDiscovery.extractHighResImage(from: html)
        #expect(url?.absoluteString == "https://cdn.example.com/twitter-card.jpg")
    }

    @Test func fallsBackToSrcsetWhenNoMetaImages() {
        let html = """
        <html><head></head><body>
        <img srcset="https://cdn.example.com/small.jpg 400w, https://cdn.example.com/large.jpg 1600w" />
        <img src="https://cdn.example.com/inline.jpg" />
        </body></html>
        """
        let url = ArticleImageDiscovery.extractHighResImage(from: html)
        #expect(url?.absoluteString == "https://cdn.example.com/large.jpg")
    }

    @Test func fallsBackToFirstImgSrcAsLastResort() {
        let html = """
        <html><head></head><body>
        <img src="https://cdn.example.com/first.jpg" />
        <img src="https://cdn.example.com/second.jpg" />
        </body></html>
        """
        let url = ArticleImageDiscovery.extractHighResImage(from: html)
        #expect(url?.absoluteString == "https://cdn.example.com/first.jpg")
    }

    @Test func returnsNilWhenNoImageAtAll() {
        let html = "<html><head></head><body><p>just text</p></body></html>"
        #expect(ArticleImageDiscovery.extractHighResImage(from: html) == nil)
    }

    @Test func returnsNilForEmptyMetaContent() {
        // Empty content attribute should not be treated as a valid image.
        let html = """
        <html><head>
        <meta property="og:image" content="">
        </head><body>
        <img src="https://cdn.example.com/inline.jpg" />
        </body></html>
        """
        let url = ArticleImageDiscovery.extractHighResImage(from: html)
        #expect(url?.absoluteString == "https://cdn.example.com/inline.jpg")
    }

    @Test func returnsNilOnUnparsableHTML() {
        // Note: SwiftSoup is famously permissive — even very malformed
        // HTML gets coerced into something parseable. So `nil` here is
        // unlikely. Confirms behavior on a degenerate string anyway.
        #expect(ArticleImageDiscovery.extractHighResImage(from: "") == nil)
    }

    // MARK: - extractLargestFromSrcset

    @Test func picksLargestWidthDescriptor() {
        let srcset = "https://cdn.example.com/100.jpg 100w, https://cdn.example.com/400.jpg 400w, https://cdn.example.com/800.jpg 800w"
        #expect(ArticleImageDiscovery.extractLargestFromSrcset(srcset) == "https://cdn.example.com/800.jpg")
    }

    @Test func picksLargestRegardlessOfOrder() {
        // Largest is in the middle.
        let srcset = "https://cdn.example.com/100.jpg 100w, https://cdn.example.com/2000.jpg 2000w, https://cdn.example.com/400.jpg 400w"
        #expect(ArticleImageDiscovery.extractLargestFromSrcset(srcset) == "https://cdn.example.com/2000.jpg")
    }

    @Test func densityDescriptorPicksHighestDensity() {
        // The parser doesn't distinguish `1x` / `2x` density
        // descriptors from `Nw` width descriptors — it just reads
        // the leading integer. For density-only srcsets that means
        // the highest-density (`2x`, `3x`) wins, which happens to
        // be what we want anyway: a 2x asset IS higher resolution
        // than a 1x asset. Pinning current behaviour here in case
        // a future "skip density descriptors" change lands.
        let srcset = "https://cdn.example.com/std.jpg 1x, https://cdn.example.com/retina.jpg 2x"
        #expect(ArticleImageDiscovery.extractLargestFromSrcset(srcset) == "https://cdn.example.com/retina.jpg")
    }

    @Test func returnsNilForEmptySrcset() {
        #expect(ArticleImageDiscovery.extractLargestFromSrcset("") == nil)
    }

    @Test func handlesSingleEntry() {
        let srcset = "https://cdn.example.com/only.jpg 600w"
        #expect(ArticleImageDiscovery.extractLargestFromSrcset(srcset) == "https://cdn.example.com/only.jpg")
    }

    @Test func ignoresMalformedDescriptors() {
        // First entry has no descriptor; second has a valid `400w`.
        // Only the second is considered.
        let srcset = "https://cdn.example.com/no-descriptor.jpg, https://cdn.example.com/valid.jpg 400w"
        #expect(ArticleImageDiscovery.extractLargestFromSrcset(srcset) == "https://cdn.example.com/valid.jpg")
    }

    @Test func handlesExtraWhitespace() {
        let srcset = "  https://cdn.example.com/100.jpg   100w  ,  https://cdn.example.com/400.jpg   400w  "
        #expect(ArticleImageDiscovery.extractLargestFromSrcset(srcset) == "https://cdn.example.com/400.jpg")
    }
}
