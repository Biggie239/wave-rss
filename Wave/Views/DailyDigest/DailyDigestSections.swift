import SwiftUI

// MARK: - Building blocks

/// Article image that fills whatever frame it is given, downsampled to
/// `targetSize` points on its longer edge. Decorative for VoiceOver.
struct DigestImage: View {
    let url: URL?
    let targetSize: CGFloat

    var body: some View {
        Color.primary.opacity(0.06)
            .overlay {
                RetryingAsyncImage(url: url, targetSize: targetSize) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Opens the article in the digest's own navigation stack.
struct DigestLink<Label: View>: View {
    let article: Article
    @ViewBuilder var label: () -> Label

    var body: some View {
        NavigationLink(value: article) {
            label()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(article.isRead ? Text("Gelesen") : Text(verbatim: ""))
    }
}

/// Feed name above a headline, set like a newspaper section label.
struct DigestKicker: View {
    let feed: RSSFeed?
    let fontFamily: ReaderFontFamily
    var onImage = false

    var body: some View {
        if let feed, !feed.title.isEmpty {
            HStack(spacing: 6) {
                FeedFaviconView(feed: feed, size: 14, cornerRadius: 3)
                    .accessibilityHidden(true)
                Text(feed.title)
                    .chromeFont(fontFamily, size: 11, weight: .bold)
                    .tracking(1)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .foregroundStyle(onImage ? AnyShapeStyle(Color.white) : AnyShapeStyle(DesignTokens.Colors.accent))
            }
        }
    }
}

/// Age and reading time. A checkmark, not only the dimmed headline, marks read articles.
struct DigestMeta: View {
    let article: Article
    let fontFamily: ReaderFontFamily
    var onImage = false
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 5) {
            if article.isRead {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            Text(ArticleRelativeTime.string(from: article.publishedAt, locale: locale))
            if let minutes = article.estimatedReadingMinutes {
                Text(verbatim: "·")
                    .accessibilityHidden(true)
                Text("\(minutes) Min.")
            }
        }
        .chromeFont(fontFamily, size: 12)
        .foregroundStyle(onImage ? AnyShapeStyle(Color.white.opacity(0.9)) : AnyShapeStyle(DesignTokens.Colors.textSecondary))
    }
}

/// Visible "read" mark for cells without a meta line, so read state is
/// never carried by the dimmed headline alone.
struct DigestReadMark: View {
    let isRead: Bool
    let fontFamily: ReaderFontFamily

    var body: some View {
        if isRead {
            Label("Gelesen", systemImage: "checkmark")
                .chromeFont(fontFamily, size: 12)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
                // The link already announces "Gelesen" as its value.
                .accessibilityHidden(true)
        }
    }
}

struct DigestHeadline: View {
    let article: Article
    let size: CGFloat
    let fontFamily: ReaderFontFamily
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Feeds ship headlines of any length; in a narrow column an unbounded
    /// one pushes its neighbours off the page. Large text gets twice the room.
    private var lineLimit: Int { dynamicTypeSize.isAccessibilitySize ? 10 : 5 }

    var body: some View {
        Text(article.title)
            .chromeFont(fontFamily, size: size, weight: .bold)
            .lineLimit(lineLimit)
            .multilineTextAlignment(.leading)
            .foregroundStyle(article.isRead ? AnyShapeStyle(DesignTokens.Colors.textSecondary) : AnyShapeStyle(Color.primary))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Thin rule with an optional section label, the way a newspaper opens a department.
struct DigestSectionHeader: View {
    let title: LocalizedStringKey?
    let fontFamily: ReaderFontFamily

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle()
                .fill(Color.primary)
                .frame(height: 1)
                .accessibilityHidden(true)
            if let title {
                Text(title)
                    .chromeFont(fontFamily, size: 11, weight: .bold)
                    .tracking(1.5)
                    .textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .padding(.top, 4)
    }
}

/// Lays articles out in equal columns with hairlines between them, row by
/// row. One column degrades to a plain stack with horizontal rules.
struct DigestColumns<Cell: View>: View {
    let articles: [Article]
    let columns: Int
    @ViewBuilder var cell: (Article) -> Cell

    private struct Row: Identifiable {
        let id: UUID
        let articles: [Article]
    }

    private var rows: [Row] {
        let size = max(1, columns)
        return stride(from: 0, to: articles.count, by: size).map { start in
            let slice = Array(articles[start..<min(start + size, articles.count)])
            return Row(id: slice[0].id, articles: slice)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.id != articles.first?.id {
                    Divider()
                }
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row.articles) { article in
                        if article.id != row.id {
                            Divider()
                        }
                        cell(article)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    // Keeps a short last row on the column grid.
                    ForEach(row.articles.count..<max(columns, row.articles.count), id: \.self) { _ in
                        Divider().hidden()
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Masthead and cover

struct DigestMasthead: View {
    let date: Date
    let onImage: Bool
    let metrics: DigestMetrics
    let fontFamily: ReaderFontFamily

    var body: some View {
        VStack(spacing: 6) {
            Text(date, format: .dateTime.weekday(.wide).day().month(.wide).year())
                .chromeFont(fontFamily, size: 11, weight: .semibold)
                .tracking(1.5)
                .textCase(.uppercase)
                .opacity(0.9)
            Text("Der Tag")
                .chromeFont(fontFamily, size: metrics.isWide ? 64 : 46, weight: .heavy)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 2) {
                Rectangle().frame(height: 1)
                Rectangle().frame(height: 1)
            }
            .padding(.top, 6)
            .accessibilityHidden(true)
        }
        .foregroundStyle(onImage ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.primary))
        .frame(maxWidth: .infinity)
        .padding(.horizontal, metrics.padding)
        // The masthead is a nameplate: it grows, but not past the cover.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Opening story on a full-bleed image, with the masthead on top of it.
struct DigestCover: View {
    let article: Article
    let feed: RSSFeed?
    let editionDate: Date
    let metrics: DigestMetrics
    let fontFamily: ReaderFontFamily

    private var teaser: String? { SummaryNormalizer.normalize(article.summary) }

    var body: some View {
        ZStack(alignment: .top) {
            DigestLink(article: article) {
                VStack(alignment: .leading, spacing: 0) {
                    // Room for the masthead, which sits outside the link.
                    Spacer(minLength: metrics.topInset + (metrics.isWide ? 150 : 120))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(article.title)
                            .chromeFont(fontFamily, size: metrics.isWide ? 44 : 34, weight: .heavy)
                            .multilineTextAlignment(.leading)
                        if let teaser {
                            Text(teaser)
                                .chromeFont(fontFamily, size: 15)
                                .lineLimit(metrics.isAccessibilitySize ? 2 : 3)
                                .opacity(0.92)
                        }
                        // Side by side, or stacked when large text needs the width.
                        let metaLayout = metrics.isAccessibilitySize
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 8))
                        metaLayout {
                            DigestKicker(feed: feed, fontFamily: fontFamily, onImage: true)
                            DigestMeta(article: article, fontFamily: fontFamily, onImage: true)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: metrics.isWide ? metrics.contentWidth * 0.66 : .infinity, alignment: .leading)
                    .padding(.horizontal, metrics.padding)
                    .padding(.bottom, 22)
                    .padding(.top, 80)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The scrim belongs to the text, not to a fixed part of the
                    // photo: a long headline on a bright image stays readable.
                    .background {
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0), location: 0),
                                .init(color: .black.opacity(0.72), location: 0.4),
                                .init(color: .black.opacity(0.9), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea(edges: .horizontal)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: metrics.topInset + (metrics.isWide ? 500 : 520), alignment: .bottomLeading)
                .background {
                    ZStack {
                        Color(white: 0.12)
                        DigestImage(url: article.imageURL, targetSize: metrics.isWide ? 1000 : 520)
                        // Keeps the masthead readable on any photo.
                        LinearGradient(
                            stops: [
                                .init(color: .black.opacity(0.7), location: 0),
                                .init(color: .black.opacity(0.5), location: 0.3),
                                .init(color: .black.opacity(0), location: 0.5)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    // Only the photo runs under the side bar that iPhone Duo
                    // reserves for status and buttons; the text stays clear of it.
                    .ignoresSafeArea(edges: .horizontal)
                }
            }
            DigestMasthead(date: editionDate, onImage: true, metrics: metrics, fontFamily: fontFamily)
                .padding(.top, metrics.topInset + 22)
                .allowsHitTesting(false)
                // Read the nameplate before the opening story it sits on.
                .accessibilitySortPriority(1)
        }
    }
}

struct DigestEditionLine: View {
    let articleCount: Int
    let sourceCount: Int
    let createdAt: Date
    let fontFamily: ReaderFontFamily

    var body: some View {
        Text("Artikel: \(articleCount) · Quellen: \(sourceCount) · Ausgabe von \(createdAt.formatted(date: .omitted, time: .shortened))")
            .chromeFont(fontFamily, size: 12)
            .foregroundStyle(DesignTokens.Colors.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
    }
}

// MARK: - Story cells

/// Headline with a small picture beside it.
struct DigestListRow: View {
    let article: Article
    let feed: RSSFeed?
    let showsThumbnail: Bool
    let fontFamily: ReaderFontFamily

    var body: some View {
        DigestLink(article: article) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    DigestKicker(feed: feed, fontFamily: fontFamily)
                    DigestHeadline(article: article, size: 18, fontFamily: fontFamily)
                    DigestMeta(article: article, fontFamily: fontFamily)
                }
                if showsThumbnail, let imageURL = article.imageURL {
                    DigestImage(url: imageURL, targetSize: 84)
                        .frame(width: 84, height: 84)
                }
            }
            .padding(.vertical, 14)
        }
    }
}

/// Picture above the headline, for the column grid.
struct DigestPictureCell: View {
    let article: Article
    let feed: RSSFeed?
    let fontFamily: ReaderFontFamily

    var body: some View {
        DigestLink(article: article) {
            VStack(alignment: .leading, spacing: 8) {
                DigestImage(url: article.imageURL, targetSize: 280)
                    .aspectRatio(4 / 3, contentMode: .fit)
                DigestKicker(feed: feed, fontFamily: fontFamily)
                DigestHeadline(article: article, size: 17, fontFamily: fontFamily)
                DigestReadMark(isRead: article.isRead, fontFamily: fontFamily)
            }
            .padding(.vertical, 12)
        }
    }
}

/// Story without an image: headline and two lines of its opening.
struct DigestBriefCell: View {
    let article: Article
    let feed: RSSFeed?
    let fontFamily: ReaderFontFamily

    var body: some View {
        DigestLink(article: article) {
            VStack(alignment: .leading, spacing: 5) {
                DigestKicker(feed: feed, fontFamily: fontFamily)
                DigestHeadline(article: article, size: 17, fontFamily: fontFamily)
                if let teaser = SummaryNormalizer.normalize(article.summary) {
                    Text(teaser)
                        .chromeFont(fontFamily, size: 14)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                DigestReadMark(isRead: article.isRead, fontFamily: fontFamily)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
        }
    }
}

/// One large image story inside the page.
struct DigestFeatureCell: View {
    let article: Article
    let feed: RSSFeed?
    let isWide: Bool
    let fontFamily: ReaderFontFamily

    var body: some View {
        DigestLink(article: article) {
            VStack(alignment: .leading, spacing: 10) {
                DigestImage(url: article.imageURL, targetSize: isWide ? 640 : 400)
                    .aspectRatio(16 / 9, contentMode: .fit)
                DigestKicker(feed: feed, fontFamily: fontFamily)
                DigestHeadline(article: article, size: isWide ? 30 : 24, fontFamily: fontFamily)
                if let teaser = SummaryNormalizer.normalize(article.summary) {
                    Text(teaser)
                        .chromeFont(fontFamily, size: 15)
                        .foregroundStyle(Color.primary.opacity(0.86))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                DigestReadMark(isRead: article.isRead, fontFamily: fontFamily)
            }
            .padding(.vertical, 14)
        }
    }
}

// MARK: - Sections

/// The three stories right under the cover.
struct DigestTopStories: View {
    let articles: [Article]
    let model: DailyDigestModel
    let metrics: DigestMetrics
    let fontFamily: ReaderFontFamily

    var body: some View {
        if !articles.isEmpty {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.primary)
                    .frame(height: 1)
                    .accessibilityHidden(true)
                DigestColumns(articles: articles, columns: metrics.columns(wide: 3, narrow: 1)) { article in
                    DigestListRow(
                        article: article,
                        feed: model.feed(for: article),
                        showsThumbnail: !metrics.isAccessibilitySize,
                        fontFamily: fontFamily
                    )
                }
            }
        }
    }
}

struct DigestBlockView: View {
    let block: DailyDigestBlock
    let showsTitle: Bool
    let model: DailyDigestModel
    let metrics: DigestMetrics
    let fontFamily: ReaderFontFamily

    var body: some View {
        switch block {
        case .pictures(let ids):
            DigestSectionHeader(title: showsTitle ? "Im Bild" : nil, fontFamily: fontFamily)
            DigestColumns(articles: model.articles(ids), columns: metrics.columns(wide: 4, narrow: 2)) { article in
                DigestPictureCell(article: article, feed: model.feed(for: article), fontFamily: fontFamily)
            }
        case .briefs(let ids):
            DigestSectionHeader(title: "Kurz notiert", fontFamily: fontFamily)
            DigestColumns(articles: model.articles(ids), columns: metrics.columns(wide: 4, narrow: 1)) { article in
                DigestBriefCell(article: article, feed: model.feed(for: article), fontFamily: fontFamily)
            }
        case .feature(let leadID, let listIDs):
            DigestSectionHeader(title: showsTitle ? "Außerdem" : nil, fontFamily: fontFamily)
            if let lead = model.article(leadID) {
                DigestFeatureBlock(
                    lead: lead,
                    list: model.articles(listIDs),
                    model: model,
                    metrics: metrics,
                    fontFamily: fontFamily
                )
            }
        }
    }
}

/// Feature story with its short list: side by side when there is room,
/// stacked otherwise.
struct DigestFeatureBlock: View {
    let lead: Article
    let list: [Article]
    let model: DailyDigestModel
    let metrics: DigestMetrics
    let fontFamily: ReaderFontFamily

    private var sideBySide: Bool { metrics.isWide && !metrics.isAccessibilitySize && !list.isEmpty }

    var body: some View {
        if sideBySide {
            HStack(alignment: .top, spacing: 14) {
                listColumn
                    .frame(width: metrics.contentWidth * 0.36)
                Divider()
                feature
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            feature
            if !list.isEmpty {
                Divider()
                listColumn
            }
        }
    }

    private var feature: some View {
        DigestFeatureCell(article: lead, feed: model.feed(for: lead), isWide: metrics.isWide, fontFamily: fontFamily)
    }

    private var listColumn: some View {
        DigestColumns(articles: list, columns: 1) { article in
            DigestListRow(
                article: article,
                feed: model.feed(for: article),
                showsThumbnail: !metrics.isAccessibilitySize,
                fontFamily: fontFamily
            )
        }
    }
}

/// End of the edition: a clear stop and one tap to clear what was skimmed.
struct DigestClosing: View {
    let unreadCount: Int
    let fontFamily: ReaderFontFamily
    let onMarkAllRead: () -> Void
    @Environment(\.waveAccentFill) private var waveAccentFill

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Rectangle().frame(height: 1)
                Rectangle().frame(height: 1)
            }
            .foregroundStyle(Color.primary)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Du bist auf dem Stand.")
                    .chromeFont(fontFamily, size: 22, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                Text("Das war die Ausgabe der letzten 24 Stunden.")
                    .chromeFont(fontFamily, size: 14)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                Button(unreadCount > 0 ? "Alle als gelesen markieren" : "Alles gelesen", action: onMarkAllRead)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .tint(waveAccentFill)
                    .disabled(unreadCount == 0)
                    .padding(.top, 10)
            }
            .multilineTextAlignment(.center)
            .padding(.top, 30)
            .padding(.bottom, 44)
        }
        .padding(.top, 8)
    }
}
