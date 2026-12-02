import Testing
import Foundation
import SwiftSoup
@testable import Wave

@MainActor
struct LazyImageResolverTests {

    // MARK: - Helpers

    private func img(from html: String) throws -> Element {
        let document = try SwiftSoup.parse(html)
        return try #require(document.select("img").first())
    }

    // MARK: - Standard src

    @Test func returnsStandardSrcWhenNoLazyAttrs() throws {
        let img = try img(from: "<img src=\"https://example.com/photo.jpg\"/>")
        #expect(LazyImageResolver.resolveURL(for: img) == "https://example.com/photo.jpg")
    }

    @Test func returnsNilWhenNothingPresent() throws {
        let img = try img(from: "<img/>")
        #expect(LazyImageResolver.resolveURL(for: img) == nil)
    }

    @Test func ignoresStubBase64DataURI() throws {
        // Tiny GIF placeholder + real lazy URL → returns the lazy URL.
        let stub = "data:image/gif;base64,R0lGODlhAQABAAAAACw="
        let html = "<img src=\"\(stub)\" data-src=\"https://cdn.example.com/real.jpg\"/>"
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://cdn.example.com/real.jpg")
    }

    @Test func ignoresKnownPlaceholderFilenames() throws {
        let html = "<img src=\"https://cdn.example.com/transparent.gif\"/>"
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == nil)
    }

    // MARK: - Lazy attributes

    @Test func prefersDataSrcOverPlaceholderSrc() throws {
        let stub = "data:image/gif;base64,R0lGODlhAQABAAAAACw="
        let html = "<img src=\"\(stub)\" data-src=\"https://cdn.example.com/real.jpg\"/>"
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://cdn.example.com/real.jpg")
    }

    @Test func prefersDataOriginalForJqueryLazyLoad() throws {
        let html = "<img src=\"placeholder.png\" data-original=\"https://cdn.example.com/real.jpg\"/>"
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://cdn.example.com/real.jpg")
    }

    @Test func handlesDataLazySrc() throws {
        let html = "<img src=\"placeholder\" data-lazy-src=\"https://cdn.example.com/real.jpg\"/>"
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://cdn.example.com/real.jpg")
    }

    // MARK: - srcset

    @Test func picksLargestFromSrcset() throws {
        let html = """
        <img srcset="https://x.com/small.jpg 300w, https://x.com/big.jpg 1200w, https://x.com/medium.jpg 800w"/>
        """
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://x.com/big.jpg")
    }

    @Test func picksLargestFromDataSrcset() throws {
        // data-srcset takes precedence over srcset (more lazy-load-aware).
        let html = """
        <img srcset="https://x.com/old.jpg 200w" data-srcset="https://x.com/new-large.jpg 1500w, https://x.com/new-small.jpg 300w"/>
        """
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://x.com/new-large.jpg")
    }

    @Test func fallsBackToFirstWhenSrcsetHasNoWidthDescriptors() throws {
        // Pixel-density-only srcsets ("1x"/"2x") have no widths.
        let html = "<img srcset=\"https://x.com/standard.jpg 1x, https://x.com/retina.jpg 2x\"/>"
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://x.com/standard.jpg")
    }

    // MARK: - Picture

    @Test func fallsBackToPictureSourceDataSrcset() throws {
        let html = """
        <picture>
          <source data-srcset="https://x.com/src-large.jpg 1500w, https://x.com/src-small.jpg 300w" type="image/webp"/>
          <img src="data:image/gif;base64,R0lGODlhAQABAAAAACw="/>
        </picture>
        """
        let document = try SwiftSoup.parse(html)
        let img = try #require(document.select("img").first())
        #expect(LazyImageResolver.resolveURL(for: img) == "https://x.com/src-large.jpg")
    }

    // MARK: - Site-specific

    @Test func upgradesMediumThumbnailToHighRes() throws {
        let html = "<img src=\"https://cdn-images-1.medium.com/max/60/1*abc.png\"/>"
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://cdn-images-1.medium.com/max/2000/1*abc.png")
    }

    @Test func extractsSubstackImageFromDataAttrsJSON() throws {
        let html = """
        <img src="placeholder.png" data-attrs='{"src":"https://substack.com/cdn/upload/abc.png","width":1456}'/>
        """
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://substack.com/cdn/upload/abc.png")
    }

    @Test func handlesEscapedSlashesInSubstackJSON() throws {
        let html = """
        <img src="placeholder.png" data-attrs='{"src":"https:\\u002F\\u002Fsubstack.com\\u002Fimg.png"}'/>
        """
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == "https://substack.com/img.png")
    }

    // MARK: - Pure srcset parser

    @Test func largestFromSrcsetParsesWidthDescriptors() {
        let srcset = "a.jpg 100w, b.jpg 800w, c.jpg 400w"
        #expect(LazyImageResolver.largestFromSrcset(srcset) == "b.jpg")
    }

    @Test func largestFromSrcsetReturnsNilForEmptyInput() {
        #expect(LazyImageResolver.largestFromSrcset("") == nil)
    }

    // MARK: - Promo-badge filtering (Phase 7b — Round-3 #4)

    @Test func stubURLDetectsGooglePreferredSourceBadge() {
        #expect(LazyImageResolver.isStubURL(
            "https://cdn.example.com/badges/google-preferred-source.png"))
        #expect(LazyImageResolver.isStubURL(
            "https://cdn.example.com/preferred-source-on-google-light.svg"))
        #expect(LazyImageResolver.isStubURL(
            "https://example.com/img/preferred-source-badge-dark.png"))
    }

    @Test func stubURLDetectsFollowOnGoogleNewsBadge() {
        #expect(LazyImageResolver.isStubURL(
            "https://example.com/follow-on-google-news.png"))
        #expect(LazyImageResolver.isStubURL(
            "https://example.com/add-to-google-news.svg"))
    }

    @Test func stubURLDoesNotFlagRegularImages() {
        #expect(LazyImageResolver.isStubURL(
            "https://cdn.example.com/article-hero.jpg") == false)
        #expect(LazyImageResolver.isStubURL(
            "https://example.com/news/photo.png") == false)
    }

    @Test func resolveURLSkipsPromoBadgeImage() throws {
        // <img src> points at a promo badge → resolveURL must return nil
        // so the renderer drops the block instead of duplicating the badge
        // (often shipped in light + dark variants back-to-back).
        let html = """
        <img src="https://cdn.example.com/badges/google-preferred-source-light.svg"/>
        """
        let img = try img(from: html)
        #expect(LazyImageResolver.resolveURL(for: img) == nil)
    }
}
