import SwiftUI
import SwiftData

// MARK: - Home onChange fingerprints

/// Cheap `onChange` keys for Home continue-reading / feed visibility.
/// Hash without allocating snapshot arrays or `"uuid:bool"` strings on every body pass.
enum HomeOnChangeFingerprints {
    static func progressChangeKey(from progress: [ReadingProgress]) -> Int {
        var hasher = Hasher()
        hasher.combine(progress.count)
        for item in progress {
            hasher.combine(item.articleID)
            hasher.combine(item.scrollPosition)
            hasher.combine(item.lastReadAt.timeIntervalSinceReferenceDate)
        }
        return hasher.finalize()
    }

    static func feedVisibilityChangeKey(from feeds: [RSSFeed]) -> Int {
        var hasher = Hasher()
        hasher.combine(feeds.count)
        for feed in feeds {
            hasher.combine(feed.id)
            hasher.combine(feed.showInHome)
            hasher.combine(feed.folder?.id)
        }
        return hasher.finalize()
    }
}

// MARK: - Continue Reading Card

struct ContinueReadingCard: View {
    let article: Article
    let progress: ReadingProgress
    /// Passed from Home's feed cache — avoids a per-row `@Query` + dictionary rebuild.
    let feedTitle: String?
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    var body: some View {
        HStack(spacing: 12) {
            // Article thumbnail — uses the retrying/downsampling pipeline so
            // the small Continue Reading card has the same reliability as the
            // main feed cards.
            if article.imageURL != nil {
                ArticleImageView(url: article.imageURL, aspectRatio: 1, targetSize: 120)
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.clear)
                    .frame(width: 60, height: 60)
                    .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        Image(systemName: "doc.text")
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                    }
            }

            VStack(alignment: .leading, spacing: 6) {
                // Article title
                Text(article.title)
                    .chromeFont(fontFamily, size: 15, weight: .medium)
                    .lineLimit(2)
                    .foregroundStyle(.primary)

                // Feed name and progress
                HStack(spacing: 8) {
                    if let feedTitle {
                        Text(feedTitle)
                            .font(.caption)
                            .foregroundStyle(DesignTokens.Colors.textSecondary)
                            .lineLimit(1)
                    }

                    Text(verbatim: "•")
                        .foregroundStyle(DesignTokens.Colors.textSecondary)

                    Text(progress.progressPercentage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DesignTokens.Colors.accent)
                }

                // Progress bar
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.12))
                            .frame(height: 4)

                        RoundedRectangle(cornerRadius: 2)
                            .fill(DesignTokens.Colors.accent)
                            .frame(width: geometry.size.width * progress.scrollPosition, height: 4)
                    }
                }
                .frame(height: 4)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(DesignTokens.Colors.textSecondary)
        }
        .padding(12)
        .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: 12))
    }
}
