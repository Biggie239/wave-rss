import Foundation

/// Decides whether an article is more likely a video post than a prose
/// article. Used by the Reader to switch the "extraction failed"
/// fallback (`extractionError == .insufficientContent`) to a
/// video-specific UX (thumbnail + "In Safari öffnen") instead of the
/// generic "Inhalt zu kurz" error view.
///
/// Conservative by design — false negatives are preferred over false
/// positives because a wrong-positive would route a real prose article
/// to Safari without the user asking. All signals are independently
/// sufficient (any one match → `true`).
nonisolated enum VideoArticleHeuristic {

    /// Title-side markers publishers use to tag video posts. Lowercase
    /// match — the comparison normalises both sides.
    private static let titleMarkers: [String] = [
        "[video]", "(video)", "watch:", "watch this:", "video:",
        "🎥", "📹", "▶"
    ]

    /// URL path fragments that indicate the page primarily hosts a video.
    private static let urlPathFragments: [String] = [
        "/video/", "/videos/", "/watch", "/embed/"
    ]

    static func isLikelyVideo(
        title: String,
        url: URL,
        contentBlocks: [ContentBlock]
    ) -> Bool {
        if matchesTitle(title) { return true }
        if matchesURL(url) { return true }
        if hasVideoBlock(contentBlocks) { return true }
        return false
    }

    // MARK: - Signals

    static func matchesTitle(_ title: String) -> Bool {
        let normalised = title.lowercased()
        return titleMarkers.contains { normalised.contains($0) }
    }

    static func matchesURL(_ url: URL) -> Bool {
        let path = url.path.lowercased()
        if urlPathFragments.contains(where: { path.contains($0) }) { return true }
        let host = (url.host ?? "").lowercased()
        if host == "youtube.com" || host.hasSuffix(".youtube.com") { return true }
        if host == "youtu.be" { return true }
        if host == "vimeo.com" || host.hasSuffix(".vimeo.com") { return true }
        return false
    }

    static func hasVideoBlock(_ blocks: [ContentBlock]) -> Bool {
        for block in blocks {
            switch block {
            case .video:
                return true
            case .embed(let html, _):
                let lower = html.lowercased()
                if lower.contains("youtube.com") || lower.contains("youtu.be")
                    || lower.contains("vimeo.com") || lower.contains("<video") {
                    return true
                }
            default:
                continue
            }
        }
        return false
    }
}
