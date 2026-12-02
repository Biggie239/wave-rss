import Foundation

nonisolated struct FeedImageDeduplicationPolicy {
    static func isLikelyDuplicateHeroImage(_ heroURL: URL, _ candidateURL: URL) -> Bool {
        let hero = normalizedComponents(for: heroURL)
        let candidate = normalizedComponents(for: candidateURL)

        if hero.absolute == candidate.absolute {
            return true
        }

        guard hero.host == candidate.host else { return false }

        if !hero.filename.isEmpty, hero.filename == candidate.filename {
            return true
        }

        if !hero.stem.isEmpty && hero.stem == candidate.stem {
            return true
        }

        return !hero.semanticStem.isEmpty && hero.semanticStem == candidate.semanticStem
    }

    static func removingDuplicateHeroImage(
        from blocks: [ContentBlock],
        heroImageURL: URL?
    ) -> [ContentBlock] {
        guard let heroImageURL else { return blocks }

        var result: [ContentBlock] = []
        result.reserveCapacity(blocks.count)
        var droppedHero = false
        let leadingWindow = min(blocks.count, 8)
        var substantiveTextBlocksSeen = 0

        for (index, block) in blocks.enumerated() {
            if !droppedHero,
               index < leadingWindow,
               substantiveTextBlocksSeen < 4,
               case .image(let url, _) = block,
               isLikelyDuplicateHeroImage(heroImageURL, url) {
                droppedHero = true
                continue
            }

            if isSubstantiveTextBlock(block) {
                substantiveTextBlocksSeen += 1
            }

            result.append(block)
        }

        return result
    }

    private static func normalizedComponents(for url: URL) -> (absolute: String, host: String, filename: String, stem: String, semanticStem: String) {
        let unwrapped = unwrappingPhotonCDN(url)
        var components = URLComponents(url: unwrapped, resolvingAgainstBaseURL: false)
        components?.query = nil
        components?.fragment = nil
        let normalizedURL = components?.url ?? unwrapped
        let filename = normalizedURL.lastPathComponent.lowercased()
        let stem = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent.lowercased()
        let semanticStem = normalizedSemanticStem(from: stem)
        return (
            absolute: normalizedURL.absoluteString.lowercased(),
            host: normalizedURL.host?.lowercased() ?? "",
            filename: filename,
            stem: stem,
            semanticStem: semanticStem
        )
    }

    /// Jetpack Photon (`i0.wp.com`, `i1.wp.com`, …) wraps WordPress image
    /// URLs as `https://i0.wp.com/<original-host>/<original-path>?...`.
    /// 9to5Mac / 9to5Google / Engadget serve the in-body hero through
    /// Photon while the feed's `<media:thumbnail>` (and `og:image`) point
    /// at the raw `9to5mac.com/wp-content/...` URL — different hosts,
    /// same image, dedup never fires. Unwrapping the proxy back to the
    /// origin host lets the existing host+stem comparison succeed.
    private static func unwrappingPhotonCDN(_ url: URL) -> URL {
        guard let host = url.host?.lowercased(),
              isPhotonHost(host) else {
            return url
        }
        // Path looks like "/9to5mac.com/wp-content/uploads/.../foo.jpg".
        // Trim the leading slash and treat the first segment as the
        // origin host. Bail out if the path doesn't actually contain a
        // host-shaped segment.
        let trimmed = url.path.drop(while: { $0 == "/" })
        guard let firstSlash = trimmed.firstIndex(of: "/") else { return url }
        let originHost = String(trimmed[..<firstSlash])
        guard originHost.contains(".") else { return url }
        let originPath = String(trimmed[firstSlash...])
        let rebuilt = "https://\(originHost)\(originPath)"
        return URL(string: rebuilt) ?? url
    }

    private static func isPhotonHost(_ host: String) -> Bool {
        // Jetpack Photon: i0–i3.wp.com. Generic catch-all for future
        // shards (`i4.wp.com` etc.) without an explicit hard-coded list.
        guard host.hasSuffix(".wp.com") else { return false }
        let firstSegment = host.split(separator: ".").first.map(String.init) ?? ""
        return firstSegment.hasPrefix("i") && firstSegment.dropFirst().allSatisfy(\.isNumber)
    }

    private static func normalizedSemanticStem(from stem: String) -> String {
        var normalized = stem

        if let variantSeparator = normalized.range(of: "~_v-") {
            normalized = String(normalized[..<variantSeparator.lowerBound])
        }

        normalized = normalized.replacingOccurrences(
            of: "[-_](\\d{2,4}x\\d{2,4}|w\\d{2,4}|h\\d{2,4})$",
            with: "",
            options: .regularExpression
        )

        return normalized.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
    }

    private static func isSubstantiveTextBlock(_ block: ContentBlock) -> Bool {
        switch block {
        case .paragraph(let text), .blockquote(let text):
            return String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines).count >= 80
        case .heading(_, let text):
            return !String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return false
        }
    }
}
