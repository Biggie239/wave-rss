import Foundation

/// Fetches Open Graph images from article URLs
/// Used to get preview images for articles that don't have images in RSS feed
nonisolated enum OGImageFetcher {

    /// Fetch og:image URL from a webpage
    /// - Parameters:
    ///   - url: The article URL to fetch og:image from
    ///   - session: Override for tests. Defaults to `.shared`.
    /// - Returns: The image URL if found, nil otherwise
    static func fetchOGImage(from url: URL, session: URLSession = .shared) async -> URL? {
        guard let fetchURL = try? HTMLFetcher.prepareFetchURL(url) else {
            return nil
        }

        // Create a request with timeout
        var request = URLRequest(url: fetchURL)
        request.timeoutInterval = 10
        request.httpMethod = "GET"

        // Set user agent to get full HTML (some sites serve different content)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)

            // Check for valid response
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode) else {
                return nil
            }

            // Convert to string (only need first ~50KB for meta tags)
            let maxBytes = min(data.count, 50_000)
            guard let html = String(data: data.prefix(maxBytes), encoding: .utf8) else {
                return nil
            }

            return extractImageURL(from: html, baseURL: fetchURL)
        } catch {
            return nil
        }
    }

    /// Extract image URL from HTML using multiple strategies.
    /// Internal for production; tests call it via `@testable`.
    static func extractImageURL(from html: String, baseURL: URL) -> URL? {
        // Strategy 1: og:image (most common)
        if let ogImage = extractMetaContent(from: html, property: "og:image") {
            return resolveURL(ogImage, base: baseURL)
        }

        // Strategy 2: twitter:image
        if let twitterImage = extractMetaContent(from: html, name: "twitter:image") {
            return resolveURL(twitterImage, base: baseURL)
        }

        // Strategy 3: twitter:image:src
        if let twitterImageSrc = extractMetaContent(from: html, name: "twitter:image:src") {
            return resolveURL(twitterImageSrc, base: baseURL)
        }

        // Strategy 4: First large image in content (fallback)
        if let firstImage = extractFirstContentImage(from: html) {
            return resolveURL(firstImage, base: baseURL)
        }

        return nil
    }

    /// Extract content from meta tag by property attribute
    private static func extractMetaContent(from html: String, property: String) -> String? {
        // Pattern: <meta property="og:image" content="URL">
        let pattern = "<meta[^>]+property=[\"']\(property)[\"'][^>]+content=[\"']([^\"']+)[\"']"
        if let match = firstMatch(pattern: pattern, in: html) {
            return match
        }

        // Also try reverse order: content before property
        let reversePattern = "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+property=[\"']\(property)[\"']"
        return firstMatch(pattern: reversePattern, in: html)
    }

    /// Extract content from meta tag by name attribute
    private static func extractMetaContent(from html: String, name: String) -> String? {
        // Pattern: <meta name="twitter:image" content="URL">
        let pattern = "<meta[^>]+name=[\"']\(name)[\"'][^>]+content=[\"']([^\"']+)[\"']"
        if let match = firstMatch(pattern: pattern, in: html) {
            return match
        }

        // Also try reverse order
        let reversePattern = "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+name=[\"']\(name)[\"']"
        return firstMatch(pattern: reversePattern, in: html)
    }

    /// Extract first content image, skipping tracking pixels, site chrome and
    /// recurring promo banners. Shares its deny list with the RSS description
    /// fallback so both paths agree on what counts as article artwork.
    private static func extractFirstContentImage(from html: String) -> String? {
        let pattern = "<img[^>]+src=[\"']([^\"']+)[\"']"

        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }

        let range = NSRange(html.startIndex..., in: html)
        for match in regex.matches(in: html, options: [], range: range) {
            guard match.numberOfRanges > 1,
                  let urlRange = Range(match.range(at: 1), in: html) else { continue }

            let imageURL = String(html[urlRange])
            if ImageFiltering.isLikelyArticleImage(imageURL) {
                return imageURL
            }
        }

        return nil
    }

    /// Helper to find first regex match
    private static func firstMatch(pattern: String, in string: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: string) else {
            return nil
        }
        return String(string[range])
    }

    /// Resolve relative URLs to absolute
    private static func resolveURL(_ urlString: String, base: URL) -> URL? {
        // Handle protocol-relative URLs
        if urlString.hasPrefix("//") {
            return URL(string: "https:" + urlString)
        }

        // Handle absolute URLs
        if urlString.hasPrefix("http://") || urlString.hasPrefix("https://") {
            return URL(string: urlString)
        }

        // Handle relative URLs
        return URL(string: urlString, relativeTo: base)?.absoluteURL
    }
}
