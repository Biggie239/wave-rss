import Testing
import Foundation
@testable import Wave

/// Regression tests for the `ArticleDedupKey` contract. The key drives both
/// ingest-time and display-time deduplication across the entire article store
/// (`FeedSubscriptionService.subscribe`, `FeedRefreshService.refreshFeed`,
/// `DuplicateArticleBackfillManager`, `HomeView.loadMoreArticles`), so a wrong
/// merge here is a user-visible "article disappeared" bug.
struct ArticleDedupKeyTests {

    // MARK: - Cross-publisher GUID collision (Codex P1, PR #7)

    /// The actually-likely-to-collide case: long opaque "post-1234..."-style
    /// guids that two unrelated WordPress installs both emit. Pre-fix these
    /// passed `isQualifiedGUID` and were trusted alone → false merge. After
    /// the fix they're namespaced by canonical article URL.
    @Test func twoFeedsSameLongOpaqueGuidDifferentURLsAreNotCollapsed() {
        let keyA = ArticleDedupKey.key(
            guid: "post-12345678",
            url: URL(string: "https://siteA.example.com/news/article-a")!,
            title: "A"
        )
        let keyB = ArticleDedupKey.key(
            guid: "post-12345678",
            url: URL(string: "https://siteB.example.com/news/article-b")!,
            title: "B"
        )
        #expect(keyA != keyB)
    }

    @Test func twoFeedsSameShortGuidDifferentURLsAreNotCollapsed() {
        // Short numeric guids ("1") were always namespaced by URL; pin the
        // existing behaviour as a regression guard.
        let keyA = ArticleDedupKey.key(
            guid: "1",
            url: URL(string: "https://siteA.example.com/post/1")!,
            title: "A"
        )
        let keyB = ArticleDedupKey.key(
            guid: "1",
            url: URL(string: "https://siteB.example.com/post/1")!,
            title: "B"
        )
        #expect(keyA != keyB)
    }

    /// Counterpart: URL- / URN- / tag-shaped guids stay trusted alone so
    /// the legitimate ARD pattern (Tagesschau + Sportschau sharing a
    /// URL-shaped guid pointing at the canonical content) still dedups
    /// across different feed hosts.
    @Test func uRLShapedGuidIsTrustedAcrossDifferentHostURLs() {
        let keyA = ArticleDedupKey.key(
            guid: "https://www.daserste.de/article/12345",
            url: URL(string: "https://www.tagesschau.de/inland/story-1.html")!,
            title: "A"
        )
        let keyB = ArticleDedupKey.key(
            guid: "https://www.daserste.de/article/12345",
            url: URL(string: "https://www.sportschau.de/wintersport/story-1.html")!,
            title: "B"
        )
        #expect(keyA == keyB)
    }

    // MARK: - Legitimate cross-feed dedup (ARD Tagesschau / Sportschau pattern)

    /// Same article republished under two feed URLs (ARD's Tagesschau and
    /// Sportschau frequently do this) shares both the article URL and the
    /// guid — should still dedup to one row.
    @Test func sameArticleAcrossTwoFeedsStillDedups() {
        let keyA = ArticleDedupKey.key(
            guid: "https://www.tagesschau.de/inland/story-123.html",
            url: URL(string: "https://www.tagesschau.de/inland/story-123.html")!,
            title: "Story"
        )
        let keyB = ArticleDedupKey.key(
            guid: "https://www.tagesschau.de/inland/story-123.html",
            url: URL(string: "https://www.tagesschau.de/inland/story-123.html")!,
            title: "Story"
        )
        #expect(keyA == keyB)
    }

    /// URL canonicalisation strips fragment + trailing slash + known
    /// tracking params (utm_*, fbclid, gclid, ref, …), so the same
    /// article with different share-attribution variants still dedups.
    @Test func trackingQueryAndFragmentIgnoredForDedup() {
        let keyClean = ArticleDedupKey.key(
            guid: "post-abc",
            url: URL(string: "https://example.com/news/story")!,
            title: "Story"
        )
        let keyDirty = ArticleDedupKey.key(
            guid: "post-abc",
            url: URL(string: "https://example.com/news/story/?utm_source=rss&fbclid=xyz#top")!,
            title: "Story"
        )
        #expect(keyClean == keyDirty)
    }

    // MARK: - Identity-bearing query params (Codex P1 round 4, PR #7)

    /// WordPress default permalinks encode identity in `?p=N`. Two such
    /// URLs on the same host MUST produce different dedup keys or the
    /// newer article gets dropped at ingest as a "duplicate".
    @Test func wordPressDefaultPermalinkIdsDontCollapse() {
        let key123 = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?p=123")!,
            title: "First Article"
        )
        let key124 = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?p=124")!,
            title: "Second Article"
        )
        #expect(key123 != key124)
    }

    /// Identity params + tracking params on the same URL: the identity
    /// portion stays, the tracking portion gets stripped. So the two
    /// shapes still dedup.
    @Test func identityParamsPreservedWhileTrackingStripped() {
        let withTracking = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?p=123&utm_source=rss&fbclid=xyz")!,
            title: "Article"
        )
        let cleanIdentity = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?p=123")!,
            title: "Article"
        )
        #expect(withTracking == cleanIdentity)
    }

    /// Query-param order shouldn't matter for dedup — the same article
    /// linked with `?p=123&category=tech` vs `?category=tech&p=123` is
    /// the same resource.
    @Test func queryParamOrderIgnoredForDedup() {
        let orderA = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?p=123&category=tech")!,
            title: "Article"
        )
        let orderB = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?category=tech&p=123")!,
            title: "Article"
        )
        #expect(orderA == orderB)
    }

    /// Query *values* are case-sensitive per RFC 3986 — `?id=AbC123` and
    /// `?id=abc123` are different resources. The canonicaliser must
    /// lowercase only the *names* (for stable matching across feeds
    /// that randomise capitalisation of the param key), not values
    /// (Codex P1 round 5, PR #7).
    @Test func caseSensitiveIdentityValuesDontCollapse() {
        let mixed = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?id=AbC123")!,
            title: "Article"
        )
        let lower = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?id=abc123")!,
            title: "Article"
        )
        #expect(mixed != lower)
    }

    /// Counterpart: param *names* with different capitalisation point
    /// at the same resource and must dedup. `?ID=123` and `?id=123`
    /// are the same article.
    @Test func caseInsensitiveParamNamesDoCollapse() {
        let upperName = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?ID=123")!,
            title: "Article"
        )
        let lowerName = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://blog.example.com/?id=123")!,
            title: "Article"
        )
        #expect(upperName == lowerName)
    }

    // MARK: - Fallback chain

    @Test func emptyGuidFallsBackToCanonicalURL() {
        let key = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "https://example.com/post/42")!,
            title: "T"
        )
        #expect(key.hasPrefix("url:"))
    }

    @Test func aboutBlankURLStillUsesURLBranch() {
        // `about:blank` parses to a URL with empty host but a `"blank"` path,
        // which `canonicalURLString` happily returns. Pin that the URL branch
        // wins over the title fallback here — title fallback is only reached
        // when canonicalisation truly yields nil (a URL with neither host
        // nor path), which is rare enough that we don't test it directly.
        let key = ArticleDedupKey.key(
            guid: "",
            url: URL(string: "about:blank")!,
            title: "Last Resort Title"
        )
        #expect(key.hasPrefix("url:"))
        #expect(key.contains("title:") == false)
    }

    // MARK: - isQualifiedGUID heuristic

    @Test func hTTPSGuidIsQualified() {
        #expect(ArticleDedupKey.isQualifiedGUID("https://example.com/post/1"))
    }

    @Test func uRNGuidIsQualified() {
        #expect(ArticleDedupKey.isQualifiedGUID("urn:uuid:550e8400-e29b-41d4-a716-446655440000"))
    }

    @Test func tagGuidIsQualified() {
        #expect(ArticleDedupKey.isQualifiedGUID("tag:example.com,2024:Post/123"))
    }

    /// URI schemes are case-insensitive per RFC 3986; some CMS exporters
    /// ship `HTTPS://…` / `URN:…` / `TAG:…` guids. The strong-qualified
    /// check must recognise them so they don't slip down to the loose /
    /// URL-namespaced branch (Codex P2 round 3, PR #7).
    @Test func uppercaseSchemeGuidsAreStronglyQualified() {
        #expect(ArticleDedupKey.isStronglyQualifiedGUID("HTTPS://example.com/post/1"))
        #expect(ArticleDedupKey.isStronglyQualifiedGUID("HTTP://example.com/post/1"))
        #expect(ArticleDedupKey.isStronglyQualifiedGUID("URN:uuid:550e8400-e29b-41d4-a716-446655440000"))
        #expect(ArticleDedupKey.isStronglyQualifiedGUID("TAG:example.com,2024:Post/123"))
    }

    /// Uppercase-scheme guids must still produce the same dedup key as
    /// their lowercase counterparts so two feeds republishing the same
    /// article with case-only-different guids dedup correctly.
    @Test func uppercaseAndLowercaseSchemeGuidsCollapseToSameKey() {
        let upper = ArticleDedupKey.key(
            guid: "HTTPS://example.com/post/1",
            url: URL(string: "https://siteA.example.com/article-a")!,
            title: "A"
        )
        let lower = ArticleDedupKey.key(
            guid: "https://example.com/post/1",
            url: URL(string: "https://siteB.example.com/article-b")!,
            title: "B"
        )
        #expect(upper == lower)
    }

    @Test func shortNumericGuidIsNotQualified() {
        #expect(ArticleDedupKey.isQualifiedGUID("12345") == false)
    }

    @Test func emptyGuidIsNotQualified() {
        #expect(ArticleDedupKey.isQualifiedGUID("") == false)
    }
}
