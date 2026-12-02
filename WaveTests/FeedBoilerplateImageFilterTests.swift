import Testing
import Foundation
@testable import Wave

struct FeedBoilerplateImageFilterTests {

    private func url(_ s: String) -> URL { URL(string: s)! }

    @Test func flagsImageRepeatedAcrossManyArticles() {
        let banner = url("https://gwb.de/wp-content/uploads/googlebevorzugt.webp")
        let lists = (0..<15).map { i in
            [url("https://gwb.de/wp-content/uploads/hero-\(i).jpg"), banner]
        }
        let boiler = FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: lists)
        #expect(boiler.contains(FeedBoilerplateImageFilter.normalized(banner)))
        #expect(boiler.contains(
            FeedBoilerplateImageFilter.normalized(url("https://gwb.de/wp-content/uploads/hero-0.jpg"))) == false)
    }

    @Test func doesNotFlagOnSmallFeeds() {
        let banner = url("https://x.de/banner.png")
        let lists = [[banner], [banner]] // only 2 articles
        #expect(FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: lists).isEmpty)
    }

    @Test func normalizationIgnoresQueryAndCase() {
        let a = url("https://x.de/A.JPG?w=1024&ssl=1")
        let b = url("https://x.de/a.jpg")
        #expect(FeedBoilerplateImageFilter.normalized(a) == FeedBoilerplateImageFilter.normalized(b))
    }

    @Test func sharedArtworkBelowProportionalBarIsNotFlagged() {
        // Codex P2: in a large feed, artwork intentionally shared by a few
        // articles (a multi-part story / event series) must NOT be treated as
        // chrome — the bar scales with feed size, not a flat count of 3.
        let sharedArt = url("https://x.de/multipart-cover.jpg")
        let banner = url("https://x.de/site-promo.png")
        let lists = (0..<20).map { i -> [URL] in
            var imgs = [url("https://x.de/hero-\(i).jpg"), banner] // banner on all 20
            if i < 4 { imgs.append(sharedArt) }                    // shared art on 4/20
            return imgs
        }
        let boiler = FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: lists)
        // Banner (20/20) is chrome; shared art (4/20, below the 50% bar) is not.
        #expect(boiler.contains(FeedBoilerplateImageFilter.normalized(banner)))
        #expect(boiler.contains(FeedBoilerplateImageFilter.normalized(sharedArt)) == false)
    }

    @Test func normalizationPreservesIdentityQueryButDropsCacheBusters() {
        // Proxy/CDN URLs carry the real image identity in the query — distinct
        // `url=` values must NOT collapse to one key.
        #expect(FeedBoilerplateImageFilter.normalized(url("https://cdn.example.com/image?url=article-1.jpg")) != FeedBoilerplateImageFilter.normalized(url("https://cdn.example.com/image?url=article-2.jpg")))
        // ...but cache-buster / resize params are still dropped.
        #expect(FeedBoilerplateImageFilter.normalized(url("https://cdn.example.com/image?url=a.jpg&w=1024&ssl=1")) == FeedBoilerplateImageFilter.normalized(url("https://cdn.example.com/image?url=a.jpg")))
    }

    @Test func queryDistinguishedHeroesAreNotAllFlaggedAsBoilerplate() {
        // Codex P2 case: a repeated banner before each unique *query-based*
        // hero. Stripping the whole query would collapse all heroes to one key,
        // flag them all, and make pick() fall back to the banner.
        let banner = url("https://cdn.example.com/proxy?url=promo-banner.png")
        let lists = (0..<6).map { i in
            [banner, url("https://cdn.example.com/proxy?url=hero-\(i).jpg")]
        }
        let boiler = FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: lists)
        #expect(boiler.contains(FeedBoilerplateImageFilter.normalized(banner)))
        #expect(boiler.contains(FeedBoilerplateImageFilter.normalized(
            url("https://cdn.example.com/proxy?url=hero-0.jpg"))) == false)
        for (i, list) in lists.enumerated() {
            #expect(FeedBoilerplateImageFilter.pick(from: list, boilerplate: boiler) == url("https://cdn.example.com/proxy?url=hero-\(i).jpg"))
        }
    }

    @Test func normalizationCollapsesSchemeAndTrailingSlash() {
        // Same asset served over http vs https, with/without a trailing slash,
        // must produce the same dedup key.
        #expect(FeedBoilerplateImageFilter.normalized(url("http://x.de/banner.png")) == FeedBoilerplateImageFilter.normalized(url("https://x.de/banner.png")))
        #expect(FeedBoilerplateImageFilter.normalized(url("https://x.de/img/")) == FeedBoilerplateImageFilter.normalized(url("https://x.de/img")))
    }

    @Test func flagsAtExactlyMinOccurrencesButNotBelow() {
        let banner = url("https://x.de/banner.png")
        // 6 articles (>= minArticles): banner in exactly 3 -> flagged.
        let atThreshold = (0..<6).map { i -> [URL] in
            i < 3 ? [url("https://x.de/hero-\(i).jpg"), banner]
                  : [url("https://x.de/hero-\(i).jpg")]
        }
        #expect(FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: atThreshold)
            .contains(FeedBoilerplateImageFilter.normalized(banner)))
        // banner in only 2 -> not flagged.
        let belowThreshold = (0..<6).map { i -> [URL] in
            i < 2 ? [url("https://x.de/hero-\(i).jpg"), banner]
                  : [url("https://x.de/hero-\(i).jpg")]
        }
        #expect(FeedBoilerplateImageFilter.boilerplateNormalizedURLs(in: belowThreshold)
            .contains(FeedBoilerplateImageFilter.normalized(banner)) == false)
    }

    @Test func pickSkipsBoilerplateButFallsBackWhenOnlyOption() {
        let banner = url("https://x.de/banner.png")
        let hero = url("https://x.de/hero.jpg")
        let boiler: Set<String> = [FeedBoilerplateImageFilter.normalized(banner)]
        // hero present -> pick hero
        #expect(FeedBoilerplateImageFilter.pick(from: [hero, banner], boilerplate: boiler) == hero)
        // only banner -> keep it rather than blank the card
        #expect(FeedBoilerplateImageFilter.pick(from: [banner], boilerplate: boiler) == banner)
        // empty -> nil
        #expect(FeedBoilerplateImageFilter.pick(from: [], boilerplate: boiler) == nil)
    }
}
