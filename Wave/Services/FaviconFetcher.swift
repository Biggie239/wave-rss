import Foundation
import SwiftSoup

@MainActor
class FaviconFetcher {
    // MARK: - Phase 5 Performance: In-memory cache for favicon URLs
    private static var faviconCache: [String: URL] = [:]
    private static var failedDomains: Set<String> = []

    /// How long to wait before retrying favicon discovery for a feed that previously failed.
    private static let retryCooldown: TimeInterval = 7 * 24 * 60 * 60 // 7 days

    /// Internal candidate used while ranking icons parsed from HTML.
    private struct IconCandidate {
        let url: URL
        let size: Int
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional.
    nonisolated deinit { }

    /// Fetch a favicon for the given feed.
    /// - Parameters:
    ///   - feed: The feed to fetch a favicon for.
    ///   - feedIconURL: Optional icon URL parsed from the feed itself (RSS `<image><url>` or
    ///     Atom `<icon>` / `<logo>`). When provided and reachable, this is preferred over web scraping.
    func fetchFavicon(for feed: RSSFeed, feedIconURL: URL? = nil) async -> URL? {
        // Check cache first
        let cacheKey = feed.url.host ?? feed.url.absoluteString
        if let cached = Self.faviconCache[cacheKey] {
            return cached
        }

        // Respect retry cooldown: if the previous attempt failed (faviconURL is nil) and
        // we're still within the cooldown window, skip expensive discovery and return
        // the Google fallback directly. This survives app restarts via the persisted
        // faviconLastAttempt timestamp — the in-memory failedDomains set alone would not.
        if feed.faviconURL == nil,
           let lastAttempt = feed.faviconLastAttempt,
           Date().timeIntervalSince(lastAttempt) < Self.retryCooldown {
            if let siteURL = feed.siteURL ?? extractDomain(from: feed.url) {
                return buildGoogleFaviconURL(for: siteURL)
            }
            return nil
        }

        // Strategy 0 (NEW): Trust the feed's own iconURL if it actually resolves
        if let feedIconURL, await urlExists(feedIconURL) {
            Self.faviconCache[cacheKey] = feedIconURL
            return feedIconURL
        }

        // Strategy 1: Try the feed's siteURL
        if let siteURL = feed.siteURL {
            if let favicon = await tryFetchFaviconParallel(from: siteURL) {
                Self.faviconCache[cacheKey] = favicon
                return favicon
            }
        }

        // Strategy 2: Extract domain from feed URL and try common patterns
        if let favicon = await tryFetchFaviconParallel(from: feed.url) {
            Self.faviconCache[cacheKey] = favicon
            return favicon
        }

        // Mark as failed and stamp the retry cooldown
        Self.failedDomains.insert(cacheKey)
        feed.faviconLastAttempt = Date()

        // Strategy 3: Use Google's favicon service as last-resort fallback
        if let siteURL = feed.siteURL ?? extractDomain(from: feed.url) {
            let googleFavicon = buildGoogleFaviconURL(for: siteURL)
            if let googleFavicon {
                Self.faviconCache[cacheKey] = googleFavicon
            }
            return googleFavicon
        }

        return nil
    }

    /// Phase 5 Optimization: Parallel favicon fetch instead of sequential.
    /// Tries common direct paths in priority order (highest quality first), then falls back to
    /// HTML parsing if no direct hit is found.
    private func tryFetchFaviconParallel(from url: URL) async -> URL? {
        guard let baseURL = extractDomain(from: url) else { return nil }

        // Common favicon locations, ordered roughly by quality (best first)
        let faviconPaths = [
            "/apple-touch-icon.png",
            "/apple-touch-icon-precomposed.png",
            "/favicon-32x32.png",
            "/favicon.ico",
            "/favicon.png",
            "/favicon-16x16.png",
            "/icon.png",
            "/icon.svg"
        ]

        let faviconURLs = faviconPaths.compactMap { path in
            URL(string: baseURL.absoluteString + path)
        }

        // Use TaskGroup for parallel HEAD requests
        var directResult: URL? = nil
        await withTaskGroup(of: URL?.self) { group in
            for faviconURL in faviconURLs {
                group.addTask {
                    if await self.urlExists(faviconURL) {
                        return faviconURL
                    }
                    return nil
                }
            }

            // Return the first successful result
            for await result in group {
                if let validURL = result {
                    group.cancelAll() // Cancel remaining tasks
                    directResult = validURL
                    break
                }
            }
        }

        // If a direct favicon was found, return it
        if let directResult {
            return directResult
        }

        // Otherwise, parse the page HTML for icon link tags
        if let htmlFavicon = await extractFaviconFromHTML(baseURL) {
            return htmlFavicon
        }

        return nil
    }

    /// Fetch the page HTML and parse it for icon link tags.
    private func extractFaviconFromHTML(_ url: URL) async -> URL? {
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 5
            request.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15",
                forHTTPHeaderField: "User-Agent"
            )

            let (data, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }

            let maxBytes = min(data.count, 100_000) // First 100KB
            guard let html = String(data: data.prefix(maxBytes), encoding: .utf8) else {
                return nil
            }

            return parseFaviconFromHTML(html, baseURL: url)
        } catch {
            return nil
        }
    }

    /// Parse a favicon URL from a raw HTML string using SwiftSoup.
    /// Public for unit testing — selects the highest-quality icon link tag (or `og:image` as last resort).
    func parseFaviconFromHTML(_ html: String, baseURL: URL) -> URL? {
        do {
            let doc = try SwiftSoup.parse(html)

            // Gather all icon link candidates. SwiftSoup's `~=` is a regex match against the
            // attribute value. We intentionally exclude mask-icon (monochrome SVG for Safari
            // pinned tabs) and fluid-icon (for Fluid.app) — both render poorly at favicon sizes.
            let selectors = [
                "link[rel=apple-touch-icon]",
                "link[rel=apple-touch-icon-precomposed]",
                "link[rel~=(?i)icon]",
                "link[rel=shortcut]"
            ]
            let excludedRels: Set<String> = ["mask-icon", "fluid-icon", "image_src"]

            var candidates: [IconCandidate] = []
            var seenURLs = Set<String>()

            for selector in selectors {
                guard let elements = try? doc.select(selector) else { continue }
                for element in elements.array() {
                    let relAttr = ((try? element.attr("rel")) ?? "").lowercased()
                    if excludedRels.contains(relAttr) { continue }

                    guard let href = try? element.attr("href"), !href.isEmpty,
                          let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL else {
                        continue
                    }
                    let key = resolved.absoluteString
                    guard !seenURLs.contains(key) else { continue }
                    seenURLs.insert(key)

                    let sizeAttr = (try? element.attr("sizes")) ?? ""
                    let size = parseSizesAttribute(sizeAttr)
                    candidates.append(IconCandidate(url: resolved, size: size))
                }
            }

            // Prefer the largest icon — higher quality wins.
            if let best = candidates.max(by: { $0.size < $1.size }) {
                return best.url
            }

            // Last resort: og:image as a brand image.
            if let ogImage = try? doc.select("meta[property=og:image]").first(),
               let content = try? ogImage.attr("content"),
               !content.isEmpty,
               let resolved = URL(string: content, relativeTo: baseURL)?.absoluteURL {
                return resolved
            }

            return nil
        } catch {
            return nil
        }
    }

    /// Parse a `sizes` attribute value like "180x180" or "any" into a comparable integer.
    /// Returns 0 when the value cannot be parsed (so larger declared sizes always rank higher).
    private func parseSizesAttribute(_ value: String) -> Int {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return 0 }
        // "any" is treated as a strong signal (often used by SVGs that scale to anything)
        if trimmed == "any" { return 1024 }

        // sizes="180x180" or "180x180 192x192" (multi-size icons) — take the first
        let firstToken = trimmed.split(separator: " ").first.map(String.init) ?? trimmed
        let parts = firstToken.split(separator: "x")
        guard let widthString = parts.first, let width = Int(widthString) else {
            return 0
        }
        return width
    }

    private func extractDomain(from url: URL) -> URL? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        return URL(string: "\(scheme)://\(host)")
    }

    /// Build a Google s2 favicon URL. `sz=128` gives noticeably crisper results than the previous `sz=64`.
    /// Internal (not private) for unit testing.
    func buildGoogleFaviconURL(for siteURL: URL) -> URL? {
        guard let host = siteURL.host else { return nil }
        return URL(string: "https://www.google.com/s2/favicons?domain=\(host)&sz=128")
    }

    /// Check whether a URL exists by issuing a HEAD request. Some servers return 405 (method not allowed)
    /// for HEAD — in that case retry with a `GET` and a `Range: bytes=0-0` header so we only download
    /// a single byte.
    private func urlExists(_ url: URL) async -> Bool {
        // First try HEAD
        do {
            var headRequest = URLRequest(url: url)
            headRequest.httpMethod = "HEAD"
            headRequest.timeoutInterval = 3

            let (_, response) = try await URLSession.shared.data(for: headRequest)
            if let httpResponse = response as? HTTPURLResponse {
                let status = httpResponse.statusCode
                if (200...299).contains(status) {
                    return true
                }
                // 405 Method Not Allowed → retry with ranged GET below
                if status != 405 {
                    return false
                }
            } else {
                return false
            }
        } catch {
            // Network error on HEAD — fall through to GET fallback
        }

        // Fallback: ranged GET requesting the first byte only
        do {
            var getRequest = URLRequest(url: url)
            getRequest.httpMethod = "GET"
            getRequest.timeoutInterval = 3
            getRequest.setValue("bytes=0-0", forHTTPHeaderField: "Range")

            let (_, response) = try await URLSession.shared.data(for: getRequest)
            if let httpResponse = response as? HTTPURLResponse {
                let status = httpResponse.statusCode
                // 206 Partial Content is what most servers return for ranged requests
                return (200...299).contains(status) || status == 206
            }
            return false
        } catch {
            return false
        }
    }
}
