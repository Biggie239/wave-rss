import Foundation

/// Canonical key used to detect the same article across feeds.
///
/// Tagesschau and Sportschau (both ARD) routinely publish the same story
/// under both feed URLs and usually share a `guid` shaped like the full
/// article URL. Many smaller feeds, however, ship guids that are just a
/// numeric post ID — those collide trivially between unrelated publishers,
/// so we only trust the guid when it looks "qualified" (URL-shaped or long
/// enough to be plausibly unique). Otherwise we fall back to the canonical
/// article URL, then to the title.
enum ArticleDedupKey {

    /// Minimum length for a guid to be trusted as globally unique without a
    /// host signal. Anything shorter is treated as a per-publisher local ID.
    nonisolated static let minTrustedGuidLength = 12

    nonisolated static func key(guid: String, url: URL, title: String) -> String {
        let canonical = canonicalURLString(for: url)

        if isStronglyQualifiedGUID(guid) {
            // URL- / URN- / tag-shaped guids carry the publisher namespace
            // in the guid itself, and ARD's Tagesschau / Sportschau cross-
            // feed dedup relies on this exact case (same content
            // republished under two feed URLs with a URL-shaped guid that
            // points at the canonical article). Trust them alone.
            return "guid:\(guid.lowercased())"
        }
        if isLooselyQualifiedGUID(guid), let canonical {
            // Long opaque guids with a separator (e.g. "post-12345678")
            // were previously trusted alone, but two unrelated WordPress
            // sites can both mint identical-looking patterns and the
            // global dedup would then merge two unrelated stories
            // (Codex P1, PR #7). Namespace by the canonical article
            // URL — same composite shape we already use for short guids.
            return "guid:\(guid.lowercased())|url:\(canonical)"
        }
        if let canonical {
            // Composite key keeps short/local guids namespaced to their
            // article URL so two publishers using guid="1" don't collide.
            if !guid.isEmpty {
                return "url:\(canonical)|gid:\(guid.lowercased())"
            }
            return "url:\(canonical)"
        }
        if !guid.isEmpty {
            return "guid:\(guid.lowercased())"
        }
        return "title:\(title.lowercased())"
    }

    /// A guid is "qualified" — non-trivial enough to be considered as a
    /// dedup signal — when it's URL- / URN- / tag-shaped (strongly
    /// qualified) or just long enough with a separator (loosely qualified).
    /// The two flavours route differently inside `key(...)`: strong guids
    /// stand alone, loose guids are URL-namespaced to avoid cross-publisher
    /// collisions on patterns like "post-12345678".
    nonisolated static func isQualifiedGUID(_ guid: String) -> Bool {
        isStronglyQualifiedGUID(guid) || isLooselyQualifiedGUID(guid)
    }

    /// URL- / URN- / tag-shaped guids carry the publisher namespace inside
    /// the guid itself (host portion of the URL, authority portion of
    /// `tag:`, scheme of `urn:`), so they are safe to use as a global key
    /// without an additional URL namespace. Prefix checks lowercase the
    /// input first because URI schemes are case-insensitive per RFC 3986
    /// — `HTTPS://…` / `URN:…` / `TAG:…` guids do appear in the wild
    /// (CMS exporters, legacy WordPress installs) and must be recognised
    /// as strongly qualified (Codex P2 round 3, PR #7).
    nonisolated static func isStronglyQualifiedGUID(_ guid: String) -> Bool {
        let trimmed = guid.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") { return true }
        if trimmed.hasPrefix("urn:") || trimmed.hasPrefix("tag:") { return true }
        return false
    }

    /// "Long opaque with a separator" — historically treated as qualified
    /// alone, but two unrelated publishers can mint identical patterns
    /// (e.g. WordPress `post-12345678`). The `key(...)` function namespaces
    /// these with the canonical article URL when one is available.
    nonisolated static func isLooselyQualifiedGUID(_ guid: String) -> Bool {
        let trimmed = guid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if isStronglyQualifiedGUID(trimmed) { return false }
        return trimmed.count >= minTrustedGuidLength &&
            (trimmed.contains("/") || trimmed.contains("-") || trimmed.contains(":"))
    }

    /// Tracking / share-attribution query parameters that are safe to strip
    /// because they don't carry article identity. WordPress default
    /// permalinks encode identity in `?p=123` and similar — those MUST be
    /// preserved so two unrelated articles on the same host don't dedup.
    /// Codex P1 round 4 on PR #7.
    nonisolated private static let trackingQueryNames: Set<String> = [
        "fbclid", "gclid", "dclid", "yclid", "msclkid", "twclid",
        "ref", "ref_src", "ref_url", "referrer",
        "mc_cid", "mc_eid",
        "_hsenc", "_hsmi", "_hsfp", "hsCtaTracking",
        "igshid", "share_id", "shareid", "trk", "icid",
        "spm", "scm", "src", "source"
    ]
    nonisolated private static let trackingQueryPrefixes: [String] = [
        "utm_", "pk_", "matomo_", "piwik_"
    ]

    /// Lowercase scheme-less `host + path[?identity-query]` with fragment
    /// and known tracking parameters stripped. Identity-bearing query
    /// values (WordPress `?p=123`, Drupal `?id=…`, etc.) are preserved so
    /// they remain part of the dedup key and unrelated articles on the
    /// same host don't collapse.
    nonisolated static func canonicalURLString(for url: URL) -> String? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.fragment = nil

        if let items = components.queryItems {
            // Filter out tracking params (match against lowercased name),
            // then lowercase ONLY the names and keep VALUES intact —
            // query values are case-sensitive per RFC 3986 §3.4, so
            // identity values like `?id=AbC123` must not collapse to
            // `?id=abc123` (Codex P1 round 5, PR #7). Sort by the
            // normalised name so equivalent URLs with params in
            // different orders still dedup.
            let kept = items.compactMap { item -> URLQueryItem? in
                let lowerName = item.name.lowercased()
                if trackingQueryNames.contains(lowerName) { return nil }
                if trackingQueryPrefixes.contains(where: { lowerName.hasPrefix($0) }) { return nil }
                return URLQueryItem(name: lowerName, value: item.value)
            }
            let sorted = kept.sorted { $0.name < $1.name }
            components.queryItems = sorted.isEmpty ? nil : sorted
        }

        let host = (components.host ?? "").lowercased()
        var path = components.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        // `components.query` is already correctly cased (we normalised the
        // queryItems above), so use it as-is — no extra `.lowercased()`.
        let query = components.query.map { "?\($0)" } ?? ""
        guard !host.isEmpty || !path.isEmpty || !query.isEmpty else { return nil }
        return "\(host)\(path)\(query)"
    }
}

