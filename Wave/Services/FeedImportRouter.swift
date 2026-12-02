import Foundation

/// Pure routing logic for incoming deep-link / "Open with…" URLs.
/// Decides whether the URL should turn into a `PendingFeedImport`
/// surfaced via the import-confirmation sheet, and how the URL maps
/// onto the actual feed source.
///
/// Handled schemes:
/// - `feed://example.com/rss` → upgraded to `https://example.com/rss`
///   (legacy scheme still emitted by some publisher pages)
/// - `wave://addfeed?url=<percent-encoded>` → custom Wave deep link
/// - `http(s)://…` pass-through (e.g. share-sheet hand-off, future
///   universal-link plumbing)
/// - `file://…rss` / `…xml` / `…atom` → local feed file (UTI hand-off)
///
/// Anything else returns `nil` so the caller can ignore.
nonisolated enum FeedImportRouter {
    enum Source: Sendable, Equatable {
        case remoteURL(URL)
        case localFile(URL)
    }

    static func route(url: URL) -> PendingFeedImport? {
        let scheme = url.scheme?.lowercased() ?? ""

        switch scheme {
        case "feed":
            // Upgrade `feed://...` → `https://...`. ATS-hardening
            // guarantees we never emit a plain-HTTP fetch from this
            // path; if a publisher only serves over HTTP the user
            // sees an explicit error instead of a silent failure.
            guard let upgraded = remoteURL(byReplacingScheme: url, with: "https") else {
                return nil
            }
            return PendingFeedImport(source: .remoteURL(upgraded))

        case "wave":
            // wave://addfeed?url=https%3A%2F%2Fexample.com%2Ffeed
            guard url.host == "addfeed",
                  let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let raw = comps.queryItems?.first(where: { $0.name == "url" })?.value,
                  let target = URL(string: raw),
                  let targetScheme = target.scheme?.lowercased(),
                  targetScheme == "http" || targetScheme == "https" else {
                return nil
            }
            return PendingFeedImport(source: .remoteURL(target))

        case "http", "https":
            return PendingFeedImport(source: .remoteURL(url))

        case "file":
            let ext = url.pathExtension.lowercased()
            guard ["rss", "xml", "atom"].contains(ext) else { return nil }
            return PendingFeedImport(source: .localFile(url))

        default:
            return nil
        }
    }

    private static func remoteURL(byReplacingScheme url: URL, with newScheme: String) -> URL? {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.scheme = newScheme
        return comps.url
    }
}

/// Sheet-presentable description of an incoming feed import. Identifiable
/// so SwiftUI's `.sheet(item:)` can drive presentation cleanly.
struct PendingFeedImport: Identifiable, Equatable {
    let id = UUID()
    let source: FeedImportRouter.Source

    var displayURL: String {
        switch source {
        case .remoteURL(let url): return url.absoluteString
        case .localFile(let url): return url.lastPathComponent
        }
    }
}
