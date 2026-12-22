import SwiftUI

struct DiscoverSectionView: View {
    let recommendations: [RecommendedFeed]
    let onSubscribe: (RecommendedFeed) -> Void
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var theme: ReadingTheme = .light
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text("Entdecken")
                .chromeFont(fontFamily, size: 18, weight: .bold)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(recommendations, id: \.url) { feed in
                        RecommendedFeedCard(feed: feed) {
                            onSubscribe(feed)
                        }
                    }
                }
                .padding(.horizontal, 1)
            }
        }
    }
}

struct RecommendedFeedCard: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    let feed: RecommendedFeed
    let onSubscribe: () -> Void
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var theme: ReadingTheme = .light
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @ScaledMetric(relativeTo: .subheadline) private var cardWidth: CGFloat = 160
    @ScaledMetric(relativeTo: .subheadline) private var cardHeight: CGFloat = 150
    /// Keeps a large-text card narrower than an iPhone screen.
    private static let maximumCardWidth: CGFloat = 280

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(feed.title)
                .chromeFont(fontFamily, size: 14, weight: .semibold)
                .lineLimit(2)

            Text(feed.description)
                .chromeFont(fontFamily, size: 12)
                .foregroundStyle(.secondary)
                .lineLimit(3)

            Spacer()

            Button(action: onSubscribe) {
                Text("Abonnieren")
                    .chromeFont(fontFamily, size: 12, weight: .medium)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(waveAccentFill))
            }
        }
        .padding(12)
        .frame(width: min(cardWidth, Self.maximumCardWidth), height: cardHeight, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                .fill(theme.codeBackground)
        )
        .hoverEffect(.highlight)
    }
}
