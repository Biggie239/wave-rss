import Foundation

/// Classifies embed HTML into typed kinds so the renderer can swap in
/// native preview cards (Twitter, Vimeo, YouTube) instead of inline
/// WKWebView. Loading the publisher's embed-widget JS in WKWebView pulls
/// in trackers + cookies + 100s of KB; a tap-to-open card stays inert
/// until the user opts in and avoids the privacy/perf cost entirely.
///
/// All extraction is regex-based on the embed HTML shipped by the feed —
/// no network, no parsing of widget-loaded DOM.
nonisolated enum EmbedReplacer {

    /// Render-time classification of an `.embed` block's HTML payload.
    enum EmbedKind: Equatable {
        case youtube(videoID: String)
        case tweet(statusID: String, username: String?)
        case vimeo(videoID: String)
        case unsupported
    }

    // MARK: - Entry Point

    /// Returns the most specific embed kind that matches the HTML. YouTube
    /// is checked first because YouTube embeds sometimes appear inside a
    /// blockquote that also references twitter.com (e.g. quoted tweets
    /// that link to a YT video).
    static func classify(_ html: String) -> EmbedKind {
        if let videoID = extractYouTubeVideoID(from: html) {
            return .youtube(videoID: videoID)
        }
        if let tweet = extractTweetID(from: html) {
            return .tweet(statusID: tweet.statusID, username: tweet.username)
        }
        if let videoID = extractVimeoVideoID(from: html) {
            return .vimeo(videoID: videoID)
        }
        return .unsupported
    }

    // MARK: - YouTube

    static func extractYouTubeVideoID(from html: String) -> String? {
        let patterns = [
            "youtube\\.com/embed/([a-zA-Z0-9_-]{11})",
            "youtube\\.com/watch\\?v=([a-zA-Z0-9_-]{11})",
            "youtu\\.be/([a-zA-Z0-9_-]{11})"
        ]
        for pattern in patterns {
            if let id = firstCapture(in: html, pattern: pattern) {
                return id
            }
        }
        return nil
    }

    // MARK: - Twitter / X

    /// Twitter status URLs come in `twitter.com/{user}/status/{id}` and
    /// `x.com/{user}/status/{id}` shape. The username is captured for the
    /// preview card label even though the navigation target is the status
    /// itself.
    static func extractTweetID(from html: String) -> (statusID: String, username: String?)? {
        let patterns = [
            "twitter\\.com/([a-zA-Z0-9_]{1,15})/status/([0-9]+)",
            "x\\.com/([a-zA-Z0-9_]{1,15})/status/([0-9]+)"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  match.numberOfRanges > 2,
                  let userRange = Range(match.range(at: 1), in: html),
                  let idRange = Range(match.range(at: 2), in: html) else {
                continue
            }
            return (statusID: String(html[idRange]), username: String(html[userRange]))
        }
        return nil
    }

    /// True when a `<blockquote>` HTML payload looks like a Twitter widget
    /// (oEmbed standard). Used in the extractor's blockquote case to route
    /// these to `.embed` instead of `.blockquote`.
    static func isTwitterBlockquote(_ html: String) -> Bool {
        let lower = html.lowercased()
        guard lower.contains("twitter-tweet") || lower.contains("twitter-video") else {
            return false
        }
        // Confirm there's a status URL inside — otherwise the class might
        // be a publisher CSS naming coincidence.
        return extractTweetID(from: html) != nil
    }

    // MARK: - Vimeo

    static func extractVimeoVideoID(from html: String) -> String? {
        let patterns = [
            "player\\.vimeo\\.com/video/([0-9]+)",
            "vimeo\\.com/video/([0-9]+)",
            "vimeo\\.com/([0-9]{6,})"
        ]
        for pattern in patterns {
            if let id = firstCapture(in: html, pattern: pattern) {
                return id
            }
        }
        return nil
    }

    // MARK: - Helpers

    private static func firstCapture(in html: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return String(html[range])
    }
}
