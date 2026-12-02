import Foundation

/// What the Daily Digest draws from: every Home feed or one folder.
nonisolated enum DailyDigestSource: Codable, Equatable, Hashable, Sendable {
    case all
    case folder(UUID)

    var homeFilter: HomeSourceFilter {
        switch self {
        case .all: .all
        case .folder(let id): .folder(id)
        }
    }

    /// Falls back to all feeds when the folder is gone or has no feeds left.
    func sanitized(folderIDsWithFeeds: Set<UUID>) -> DailyDigestSource {
        switch self {
        case .all:
            return .all
        case .folder(let id):
            return folderIDsWithFeeds.contains(id) ? self : .all
        }
    }
}

/// The fields the composer needs from an article. Keeps the selection logic
/// free of SwiftData so it runs in plain unit tests.
nonisolated struct DailyDigestCandidate: Equatable, Sendable {
    let id: UUID
    let feedID: UUID?
    let publishedAt: Date
    let hasImage: Bool
}

/// One newspaper section below the top stories.
nonisolated enum DailyDigestBlock: Codable, Equatable, Sendable, Identifiable {
    /// Image stories in a column grid.
    case pictures([UUID])
    /// Stories without an image, set as short text items.
    case briefs([UUID])
    /// One large image story with a short list beside or below it.
    case feature(lead: UUID, list: [UUID])

    var id: String {
        switch self {
        case .pictures(let ids): "pictures-\(ids.first?.uuidString ?? "empty")"
        case .briefs(let ids): "briefs-\(ids.first?.uuidString ?? "empty")"
        case .feature(let lead, _): "feature-\(lead.uuidString)"
        }
    }

    var articleIDs: [UUID] {
        switch self {
        case .pictures(let ids), .briefs(let ids): ids
        case .feature(let lead, let list): [lead] + list
        }
    }
}

/// Where each article of an edition sits on the page.
nonisolated struct DailyDigestLayout: Codable, Equatable, Sendable {
    /// Full-bleed opening image story. `nil` when no article has an image.
    var cover: UUID?
    var top: [UUID]
    var blocks: [DailyDigestBlock]

    static let empty = DailyDigestLayout(cover: nil, top: [], blocks: [])

    var articleIDs: [UUID] {
        (cover.map { [$0] } ?? []) + top + blocks.flatMap(\.articleIDs)
    }

    var isEmpty: Bool { articleIDs.isEmpty }

    var firstPicturesBlockID: String? {
        blocks.first { if case .pictures = $0 { true } else { false } }?.id
    }

    var firstFeatureBlockID: String? {
        blocks.first { if case .feature = $0 { true } else { false } }?.id
    }

    /// Drops articles that no longer exist (pruned or deleted since the
    /// edition was built) without reshuffling the rest of the page.
    func keeping(_ existing: Set<UUID>) -> DailyDigestLayout {
        var result = DailyDigestLayout.empty
        result.cover = cover.flatMap { existing.contains($0) ? $0 : nil }
        result.top = top.filter(existing.contains)
        result.blocks = blocks.compactMap { block in
            switch block {
            case .pictures(let ids):
                let kept = ids.filter(existing.contains)
                return kept.isEmpty ? nil : .pictures(kept)
            case .briefs(let ids):
                let kept = ids.filter(existing.contains)
                return kept.isEmpty ? nil : .briefs(kept)
            case .feature(let lead, let list):
                var kept = ([lead] + list).filter(existing.contains)
                guard !kept.isEmpty else { return nil }
                let newLead = kept.removeFirst()
                return .feature(lead: newLead, list: kept)
            }
        }
        return result
    }
}

/// A built edition. It stays as it is until the reader asks for a new one.
nonisolated struct DailyDigestEdition: Codable, Equatable, Sendable {
    var createdAt: Date
    var source: DailyDigestSource
    var layout: DailyDigestLayout
    /// Number of distinct feeds in the edition, for the line under the masthead.
    var sourceCount: Int

    /// After a full window none of the edition is "the last 24 hours" any more.
    func isStale(now: Date) -> Bool {
        now.timeIntervalSince(createdAt) >= DailyDigestComposer.window
    }
}

/// Picks and arranges the articles of an edition.
nonisolated enum DailyDigestComposer {
    static let window: TimeInterval = 24 * 60 * 60
    /// An edition is finite: enough for a few minutes, not another endless list.
    static let maxArticles = 24
    static let topStoryCount = 3
    static let picturesPerBlock = 4
    static let featureListCount = 3

    /// Mixes the sources: every feed gets a turn before any feed gets a
    /// second one, so a prolific feed cannot fill the edition on its own.
    /// Feeds are ordered by their newest article, articles by date.
    static func select(_ candidates: [DailyDigestCandidate], limit: Int = maxArticles) -> [DailyDigestCandidate] {
        guard limit > 0 else { return [] }
        var groups: [UUID?: [DailyDigestCandidate]] = [:]
        for candidate in candidates {
            groups[candidate.feedID, default: []].append(candidate)
        }
        var queues = groups.values
            .map { $0.sorted(by: isNewer) }
            .sorted { lhs, rhs in
                guard let left = lhs.first, let right = rhs.first else { return !lhs.isEmpty }
                return isNewer(left, right)
            }

        var selected: [DailyDigestCandidate] = []
        var round = 0
        while selected.count < limit {
            var tookAny = false
            for index in queues.indices where round < queues[index].count {
                selected.append(queues[index][round])
                tookAny = true
                if selected.count == limit { break }
            }
            if !tookAny { break }
            round += 1
        }
        queues.removeAll()
        return selected
    }

    /// Image stories take the large places; stories without an image become
    /// short text items after the first block.
    static func layout(for selected: [DailyDigestCandidate]) -> DailyDigestLayout {
        var withImage = selected.filter(\.hasImage).map(\.id)
        var withoutImage = selected.filter { !$0.hasImage }.map(\.id)
        var layout = DailyDigestLayout.empty

        if withImage.isEmpty {
            // No picture today: the first headlines open the page as text.
            layout.top = take(topStoryCount, from: &withoutImage)
        } else {
            layout.cover = withImage.removeFirst()
            layout.top = take(topStoryCount, from: &withImage)
        }

        var picturesTurn = true
        var briefsPlaced = withoutImage.isEmpty
        while !withImage.isEmpty {
            if picturesTurn, withImage.count >= 2 {
                let evenCount = min(picturesPerBlock, withImage.count / 2 * 2)
                layout.blocks.append(.pictures(take(evenCount, from: &withImage)))
            } else {
                let lead = withImage.removeFirst()
                layout.blocks.append(.feature(lead: lead, list: take(featureListCount, from: &withImage)))
            }
            if !briefsPlaced {
                layout.blocks.append(.briefs(withoutImage))
                briefsPlaced = true
            }
            picturesTurn.toggle()
        }
        if !briefsPlaced {
            layout.blocks.append(.briefs(withoutImage))
        }
        return layout
    }

    static func compose(_ candidates: [DailyDigestCandidate], limit: Int = maxArticles) -> DailyDigestLayout {
        layout(for: select(candidates, limit: limit))
    }

    private static func isNewer(_ lhs: DailyDigestCandidate, _ rhs: DailyDigestCandidate) -> Bool {
        if lhs.publishedAt != rhs.publishedAt { return lhs.publishedAt > rhs.publishedAt }
        // Stable order for equal timestamps, so an edition is reproducible.
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func take(_ count: Int, from ids: inout [UUID]) -> [UUID] {
        let taken = Array(ids.prefix(count))
        ids.removeFirst(taken.count)
        return taken
    }
}
