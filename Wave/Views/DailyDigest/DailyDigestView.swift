import SwiftData
import SwiftUI

/// Layout inputs every digest section shares. Derived from the measured
/// container, never from the device type, so split view, Stage Manager and
/// the folded or unfolded iPhone Duo all get the layout that fits.
struct DigestMetrics: Equatable {
    var width: CGFloat = 0
    /// Height of status bar plus navigation bar when the cover runs beneath them.
    var topInset: CGFloat = 0
    var isAccessibilitySize = false

    var isWide: Bool { width >= 620 }
    var padding: CGFloat { isWide ? 34 : 18 }
    var contentWidth: CGFloat { max(0, min(width, 1040) - padding * 2) }

    /// Accessibility text sizes halve the column count so headlines keep room.
    func columns(wide: Int, narrow: Int) -> Int {
        let base = isWide ? wide : narrow
        return isAccessibilitySize ? max(1, base / 2) : base
    }
}

/// Full-screen "edition of the day": unread articles of the last 24 hours,
/// arranged like a newspaper page (B-087).
struct DailyDigestView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var feeds: [RSSFeed]
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @State private var model = DailyDigestModel()
    @State private var metrics = DigestMetrics()

    /// The cover runs beneath the bar where the system draws bar buttons on
    /// glass (iOS 26+). iOS 18.6 keeps the standard bar above the page.
    private var coverRunsBeneathBar: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            ZStack {
                WaveBackground()
                // Measures the safe area before the page ignores it.
                Color.clear
                    .onGeometryChange(for: DigestContainer.self) { proxy in
                        DigestContainer(width: proxy.size.width, topInset: proxy.safeAreaInsets.top)
                    } action: { container in
                        metrics.width = container.width
                        metrics.topInset = coverRunsBeneathBar ? container.topInset : 0
                    }
                if let edition = model.edition, metrics.width > 0 {
                    if edition.layout.isEmpty {
                        DigestEmptyState()
                    } else {
                        DigestPage(edition: edition, model: model, metrics: metrics, fontFamily: fontFamily) {
                            model.markAllAsRead(context: modelContext)
                        }
                        .accessibilityIdentifier("dailyDigest.page")
                        .ignoresSafeArea(edges: coverRunsBeneathBar ? .top : [])
                        // A new edition starts at its masthead.
                        .id(edition.createdAt)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(coverRunsBeneathBar ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Schließen", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("dailyDigest.closeButton")
                }
                ToolbarItem(placement: .principal) {
                    DigestSourceMenu(
                        source: model.source,
                        folders: HomeSourceFilter.foldersWithFeeds(folders: folders, feeds: feeds)
                    ) { newSource in
                        model.setSource(newSource, context: modelContext)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Neue Ausgabe erstellen", systemImage: "arrow.clockwise") {
                        model.rebuild(context: modelContext)
                    }
                }
            }
            .articleReaderDestination()
        }
        // Articles open inside the digest, also on the three-column iPad,
        // where rows would otherwise select into the column behind the cover.
        .environment(\.iPadArticleSelection, nil)
        .onChange(of: dynamicTypeSize.isAccessibilitySize, initial: true) { _, isAccessibilitySize in
            metrics.isAccessibilitySize = isAccessibilitySize
        }
        .task {
            if !model.hasLoaded {
                model.load(context: modelContext, feeds: feeds)
            }
        }
    }
}

private nonisolated struct DigestContainer: Equatable {
    var width: CGFloat
    var topInset: CGFloat
}

/// Chooses between all feeds and one folder. Hidden while there is nothing to choose.
private struct DigestSourceMenu: View {
    let source: DailyDigestSource
    let folders: [Folder]
    let onSelect: (DailyDigestSource) -> Void

    private var title: String {
        if case .folder(let id) = source, let folder = folders.first(where: { $0.id == id }) {
            return folder.name
        }
        return String(localized: "Alle Feeds")
    }

    var body: some View {
        if !folders.isEmpty {
            Menu {
                Picker("Quelle", selection: Binding(get: { source }, set: onSelect)) {
                    Text("Alle Feeds").tag(DailyDigestSource.all)
                    ForEach(folders) { folder in
                        Text(folder.name).tag(DailyDigestSource.folder(folder.id))
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .waveLiquidGlass(tier: .control, shape: Capsule())
            }
            .accessibilityLabel(Text("Quelle"))
            .accessibilityValue(Text(title))
        }
    }
}

private struct DigestEmptyState: View {
    var body: some View {
        ContentUnavailableView(
            "Nichts Neues",
            systemImage: "newspaper",
            description: Text("In den letzten 24 Stunden gibt es keine ungelesenen Artikel.")
        )
    }
}

/// The scrolling page. Sections are lazy so images below the fold load on demand.
private struct DigestPage: View {
    let edition: DailyDigestEdition
    let model: DailyDigestModel
    let metrics: DigestMetrics
    let fontFamily: ReaderFontFamily
    let onMarkAllRead: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let cover = edition.layout.cover.flatMap(model.article) {
                    DigestCover(
                        article: cover,
                        feed: model.feed(for: cover),
                        editionDate: edition.createdAt,
                        metrics: metrics,
                        fontFamily: fontFamily
                    )
                } else {
                    DigestMasthead(date: edition.createdAt, onImage: false, metrics: metrics, fontFamily: fontFamily)
                        .padding(.top, metrics.topInset + 22)
                }

                VStack(spacing: 0) {
                    DigestEditionLine(
                        articleCount: edition.layout.articleIDs.count,
                        sourceCount: edition.sourceCount,
                        createdAt: edition.createdAt,
                        fontFamily: fontFamily
                    )
                    DigestTopStories(
                        articles: model.articles(edition.layout.top),
                        model: model,
                        metrics: metrics,
                        fontFamily: fontFamily
                    )
                    ForEach(edition.layout.blocks) { block in
                        DigestBlockView(
                            block: block,
                            showsTitle: block.id == edition.layout.firstPicturesBlockID
                                || block.id == edition.layout.firstFeatureBlockID,
                            model: model,
                            metrics: metrics,
                            fontFamily: fontFamily
                        )
                    }
                    DigestClosing(unreadCount: model.unreadCount, fontFamily: fontFamily, onMarkAllRead: onMarkAllRead)
                }
                .padding(.horizontal, metrics.padding)
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
            }
        }
        .modifier(DigestSoftTopEdge())
    }
}

/// Soft fade under the bar instead of a hard band across the cover image.
private struct DigestSoftTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}
