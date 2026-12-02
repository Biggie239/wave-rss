import Testing
import Foundation
@testable import Wave

struct ImageFilteringTests {

    @Test func rejectsTrackingPixels() {
        #expect(ImageFiltering.isLikelyArticleImage("https://cdn.example.com/1x1.png") == false)
        #expect(ImageFiltering.isLikelyArticleImage("https://stats.example.com/pixel.gif") == false)
        #expect(ImageFiltering.isLikelyArticleImage("https://t.example.com/tracking.png") == false)
    }

    @Test func rejectsCaschyPromoBanner() {
        // The recurring "Als bevorzugte Quelle auf Google" banner Caschy's
        // Blog inlines in every item description.
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://stadt-bremerhaven.de/wp-content/uploads/2024/bevorzugte-quelle.png"
        ) == false)
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://example.com/wp-content/uploads/2024/google-news-promo.png"
        ) == false)
    }

    @Test func rejectsSiteChrome() {
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/logo.svg") == false)
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/share-button.png") == false)
        #expect(ImageFiltering.isLikelyArticleImage("https://gravatar.com/avatar/abc") == false)
        #expect(ImageFiltering.isLikelyArticleImage("data:image/png;base64,AAAA") == false)
    }

    @Test func acceptsRealArticleImage() {
        #expect(ImageFiltering.isLikelyArticleImage("https://images.example.com/2024/cover.jpg"))
        #expect(ImageFiltering.isLikelyArticleImage("https://cdn.example.com/articles/42/hero.jpeg"))
        #expect(ImageFiltering.isLikelyArticleImage("https://images.tagesschau.de/foo/bar.webp"))
    }

    @Test func acceptsHeroWithLogoInDescriptiveName() {
        // GoogleWatchBlog (and most tech-news publishers) routinely run
        // articles *about* logos, so a real WordPress hero often contains the
        // substring "logo" while still carrying a dimension suffix. These must
        // pass — only true site chrome (stem == logo / *-logo / *_logo) is denied.
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://www.googlewatchblog.de/wp-content/uploads/gemini-omni-logo-1024x576.jpg"
        ))
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://www.googlewatchblog.de/wp-content/uploads/google-workspace-new-logos-2026-1024x576.jpg"
        ))
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://www.googlewatchblog.de/wp-content/uploads/gemini-logo-fun-1024x646.jpg"
        ))
        // Plural "logos" stem must not trip the "-logo" suffix rule, even
        // without a dimension suffix.
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/our-logos.png"))
    }

    @Test func stillRejectsSiteChromeLogos() {
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/logo.svg") == false)
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/logo.png") == false)
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/site-logo.png") == false)
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/header_logo.webp") == false)
    }

    @Test func rejectsDimensionSuffixedBareSiteLogo() {
        // A bare site logo with a WordPress dimension suffix is still chrome.
        #expect(ImageFiltering.isLikelyArticleImage("https://example.com/logo-300x100.png") == false)
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://cdn.example.com/image?url=logo-512x512.png") == false)
        // A descriptive hero with "logo" as one token among several + dims
        // must still pass (regression guard against over-stripping).
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://example.com/gemini-omni-logo-1024x576.jpg"))
    }

    @Test func rejectsProxiedSiteLogoCarriedInQuery() {
        // Image proxies carry the real filename in the query; a proxied site
        // logo must still be rejected even though the path stem is generic.
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://cdn.example.com/image?url=site-logo.png") == false)
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://images.weserv.nl/?url=https://x.de/logo.svg") == false)
        // ...but a proxied real hero with "logo" as a descriptive token passes.
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://cdn.example.com/image?url=gemini-omni-logo-1024x576.jpg"))
    }

    @Test func rejectsGoogleWatchBlogBanner() {
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://www.googlewatchblog.de/wp-content/uploads/googlebevorzugt.webp"
        ) == false)
    }

    @Test func rejectsVGWortTrackingPixel() {
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://ssl-vg03.met.vgwort.de/na/96a0c46d268e4f6d833c727188e08f82"
        ) == false)
    }

    @Test func acceptsGoogleUserContentCDN() {
        // Blogspot and a number of other publishers serve real article art
        // from googleusercontent.com — the old bare "google" deny token
        // blocked these incorrectly.
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://blogger.googleusercontent.com/img/b/abc/AVvX/hero.jpg"
        ))
        #expect(ImageFiltering.isLikelyArticleImage(
            "https://lh3.googleusercontent.com/proxy/article-hero.png"
        ))
    }

    /// Compile-time regression guard for the strict-concurrency fix: the filter
    /// must be invocable from a `nonisolated` context, exactly as the
    /// `nonisolated` `HTMLStripper` and `RSSParser` call sites do. Before
    /// `ImageFiltering` was declared `nonisolated`, this synchronous call from a
    /// nonisolated context failed to compile under `-strict-concurrency=complete`.
    @Test func callableFromNonisolatedContext() {
        #expect(Self.classifyOffMainActor("https://images.example.com/2024/cover.jpg"))
        #expect(Self.classifyOffMainActor("https://cdn.example.com/1x1.png") == false)
    }

    /// Mirrors the nonisolated parser call sites — synchronous, off-MainActor.
    nonisolated static func classifyOffMainActor(_ url: String) -> Bool {
        ImageFiltering.isLikelyArticleImage(url)
    }
}
