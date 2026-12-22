import SwiftUI
import SwiftData
import StoreKit
import Translation
import OSLog
import os.signpost

// MARK: - ReaderScrollState

/// Observable scroll-position container. Isolating the scroll metrics into
/// this `@Observable` class means only the views that read them
/// re-evaluate on scroll — not the entire `ReaderView` body with its
/// article content, hero, and block renderer.
@Observable
final class ReaderScrollState {
    var metrics = ReaderScrollMetrics.zero

    nonisolated deinit {}

    var readingProgress: Double { metrics.progress }
}

struct ReaderView: View {
    // Internal access lets the extensions in `ReaderView+*.swift` reach
    // the state. Objects stay `private` behind a read-only accessor:
    // SwiftUI only defers an initial value when the getter is private,
    // otherwise every parent update would allocate a throwaway instance.
    @Environment(\.modelContext) var modelContext
    @Environment(\.layoutContinuity) private var layoutContinuity
    @Environment(\.tabBarVisibility) var isTabBarVisible
    @Environment(\.dismiss) private var dismiss
    /// `false` in iPad three-column detail (F-011); default `true` elsewhere.
    @Environment(\.readerShowsBackButton) private var showsBackButton
    @Environment(\.iPadColumnPresentation) private var columnPresentation
    @Environment(\.requestReview) private var requestReview
    @State private var continuityToken: Int?
    /// Observed so title/body fonts recompose when Dynamic Type changes.
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Query private var feeds: [RSSFeed]
    let article: Article

    @State var feedManager: FeedManager?
    @State var offlineManager: OfflineManager?
    @State var isExtractingContent = false
    @State var isDownloading = false
    @State var showFullContent = false
    @State var showDownloadToast = false
    @State var downloadToastMessage = ""
    /// Scroll position tracking isolated into its own observable so writes
    /// at 60 Hz don't re-evaluate the full `ReaderView` body.
    @State private var scrollStateStorage = ReaderScrollState()
    var scrollState: ReaderScrollState { scrollStateStorage }
    @State var scrollPosition = ScrollPosition()
    @State var contentBlocks: [ContentBlock] = []
    /// Deferred structured-parse owner — cancelled on disappear / replace
    /// so leaving a large article does not publish into a dead Reader.
    @State var deferredStructuredParseTask: Task<Void, Never>?
    /// Per-Reader single-flight queue — never share across windows/scenes.
    @State private var structuredParseFlightStorage = ReaderStructuredParseFlight()
    var structuredParseFlight: ReaderStructuredParseFlight { structuredParseFlightStorage }
    @State var hasAutoPresentedFullContent = false
    @State var savedProgress: ReadingProgress?
    @State var restorePlan = ReaderRestorePlan()
    @State var showSummaryCard = false
    @State var isGeneratingSummary = false
    @State var summaryErrorMessage: String?
    @State var showTranslation = false
    /// Hero photo still fills the zone under the top bar; the top scroll-edge
    /// veil is switched off meanwhile (`ReaderHeroPolicy.heroCoversTopEdge`).
    @State private var heroCoversTopEdge = true
    let routeCenter = IntentRouteCenter.shared
    @Namespace var readerGlassNamespace
    @AppStorage("readerFontSize") var fontSize: Double = 17
    @AppStorage("readerLineSpacing") var lineSpacing: Double = 10
    @AppStorage("readerDensity") private var readerDensity: ReaderDensity = .comfortable
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) var readingTheme: ReadingTheme = .light
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) var fontFamily: ReaderFontFamily = .sfPro
    let contentQualityValidator = ContentQualityValidator()

    // MARK: - Cached per-article properties (computed once, not per body eval)

    /// Cached source label — set once on appear / feeds change, not rebuilt
    /// per body evaluation. The raw `feedByID` dict was O(n) per frame when
    /// `scrollOffset` triggered a full re-render at 60–120 Hz.
    @State var cachedSourceLabel: String? = nil

    /// In-flight `ReaderOpen` interval; ended when first readable body is ready.
    @State var readerOpenSignpostState: OSSignpostIntervalState? = nil
    /// Last emitted ~10% scroll bucket (avoids per-frame Points-of-Interest spam).
    @State var lastReaderScrollBucket: Int = -1

    /// The hero image URL that ran out of retries. Tied to the URL so a
    /// later image for the same article is tried again.
    @State var failedHeroImageURL: URL?

    /// iOS 26+: both reader variants use the system bars — actions on top,
    /// share, copy link and favorite in a bottom bar (B-079). iOS 18.6 keeps
    /// the floating nav over the hero and the actions in the content.
    var usesSystemReaderBars: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    var hasHero: Bool {
        ReaderHeroPolicy.showsHero(imageURL: article.imageURL, failedImageURL: failedHeroImageURL)
    }

    var sourceLabel: String? { cachedSourceLabel }

    var domainLabel: String? {
        article.url.host?.replacingOccurrences(of: "www.", with: "")
    }

    var paywallStatus: PaywallStatus {
        PaywallStatus.from(kind: article.paywallStatusKind, reasonRaw: article.paywallReasonRaw)
    }

    /// Widest the text column gets, following the Reader size setting and
    /// Dynamic Type (`ReaderMeasure`).
    private var readableColumnWidth: CGFloat {
        ReaderMeasure.maxColumnWidth(readerFontSize: fontSize, dynamicTypeSize: dynamicTypeSize)
    }

    /// Forwarding accessor so extension code and `saveReadingProgress` can
    /// still read `readingProgress` without knowing about `scrollState`.
    var readingProgress: Double { scrollState.readingProgress }

    /// Plain-text source the user actually sees in the Reader.
    /// Delegated to `ReaderTranslationTextSource` so the fallback chain
    /// (blocks → fullContent → summary → title) is unit-testable
    /// independent of SwiftUI.
    var articleTextForTranslation: String {
        ReaderTranslationTextSource.text(
            blocks: contentBlocks,
            fullContent: article.fullContent,
            summary: article.summary,
            title: article.title
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            WaveBackground()

            ScrollViewReader { _ in
                ScrollView {
                    // Wrap the offset-tracking GeometryReader and the
                    // article VStack in a single zero-spacing VStack —
                    // otherwise the implicit ~8pt default-spacing between
                    // ScrollView's two top-level children opens a thin
                    // white strip above the hero on iPhone (visible
                    // because `.ignoresSafeArea(edges: .top)` extends
                    // the ScrollView to the very top of the screen).
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                        if hasHero, let imageURL = article.imageURL {
                            ReaderHero(
                                imageURL: imageURL,
                                sourceLabel: sourceLabel,
                                readingMinutes: article.estimatedReadingMinutes,
                                onImageFailed: { failedURL in
                                    withAnimation(.easeOut(duration: 0.25)) {
                                        failedHeroImageURL = failedURL
                                    }
                                }
                            )
                            // Bool-only geometry read: flips at most twice per
                            // pass over the hero, so the body does not
                            // re-evaluate on every scrolled frame.
                            .onGeometryChange(for: Bool.self) { proxy in
                                ReaderHeroPolicy.heroCoversTopEdge(
                                    heroBottom: proxy.frame(in: .named(ReaderHeroPolicy.readerSpace)).maxY,
                                    topBarZoneBottom: 0
                                )
                            } action: { covers in
                                heroCoversTopEdge = covers
                            }
                        }

                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            if hasHero {
                                Text(ArticleExtractor.decodeHTMLEntities(article.title))
                                    .font(fontFamily.scaledHeadingFont(size: 24))
                                    .foregroundStyle(readingTheme.textColor)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                noHeroHeader
                            }

                            ReaderMetaRow(
                                author: article.author,
                                publishedAt: article.publishedAt,
                                domain: domainLabel,
                                articleURL: article.url,
                                articleTitle: article.title,
                                theme: readingTheme,
                                showsSharePill: !usesSystemReaderBars
                            )

                            if !usesSystemReaderBars {
                                ReaderShareStrip(
                                    isFavorite: article.isStarred,
                                    theme: readingTheme,
                                    onCopyLink: { copyArticleLink() },
                                    onToggleFavorite: { try? feedManager?.toggleStar(article) }
                                )
                            }

                            if showSummaryCard {
                                AISummaryCardView(
                                    article: article,
                                    isGenerating: isGeneratingSummary,
                                    errorMessage: summaryErrorMessage,
                                    onRetry: summaryErrorMessage == nil ? nil : {
                                        Task { await generateSummaryIfNeeded(forceRetry: true) }
                                    }
                                )
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            if paywallStatus.isPaywalled, showFullContent {
                                PaywallBanner(
                                    status: paywallStatus,
                                    articleURL: article.url,
                                    theme: readingTheme
                                )
                            }

                            articleBody

                            extractActionView
                                .padding(.top, DesignTokens.Spacing.md)
                        }
                        // Readable line length on wide columns (B-083): the
                        // text stops growing and is centered; the hero above
                        // stays full-bleed.
                        .frame(maxWidth: readableColumnWidth, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.top, hasHero ? DesignTokens.Spacing.md : DesignTokens.Spacing.sm)
                        .padding(.bottom, 100)
                        .frame(maxWidth: .infinity)
                    }
                    }
                }
                .scrollIndicators(.hidden)
                .modifier(ReaderScrollEdgeEffect(hidesTop: hasHero && heroCoversTopEdge))
                .ignoresSafeArea(edges: hasHero ? .top : [])
                .scrollPosition($scrollPosition)
                // Scroll geometry, not a GeometryReader preference: inside
                // this ScrollView the preference fired once with 0 and never
                // again, so progress stayed at 0 and was never saved (B-084).
                .onScrollGeometryChange(for: ReaderScrollMetrics.self) { geometry in
                    ReaderScrollMetrics(
                        offset: geometry.contentOffset.y + geometry.contentInsets.top,
                        contentHeight: geometry.contentSize.height,
                        viewportHeight: geometry.containerSize.height
                    )
                } action: { oldMetrics, newMetrics in
                    scrollState.metrics = newMetrics
                    if newMetrics.contentHeight != oldMetrics.contentHeight
                        || newMetrics.viewportHeight != oldMetrics.viewportHeight {
                        restoreSavedScrollPositionIfNeeded()
                    }
                }
                .onScrollPhaseChange { _, newPhase in
                    // A finger on the article ends automatic restoring, so
                    // later layout growth never yanks the reader away.
                    if newPhase == .tracking || newPhase == .interacting {
                        restorePlan.userDidTakeOver()
                    }
                }
                .accessibilityIdentifier("reader.root")
            }

            // Reading progress bar — rendered in its own child expression so
            // only it re-evaluates when `scrollState` changes at 60 Hz; the
            // rest of the ZStack (hero, content, nav) stays stable.
            ReaderProgressOverlay(
                scrollState: scrollState,
                showFullContent: showFullContent,
                tint: readingTheme.accentColor,
                lastScrollBucket: $lastReaderScrollBucket
            )

            // Floating nav over the hero: iOS 18.6 only (B-079).
            if hasHero && !usesSystemReaderBars {
                FloatingReaderNav(
                    showsBackButton: showsBackButton,
                    isBookmarked: article.isReadLater,
                    isSummaryShown: showSummaryCard,
                    onBack: { dismiss() },
                    onRevealList: columnPresentation?.readerNeedsListReveal == true
                        ? { columnPresentation?.revealList() }
                        : nil,
                    onToggleBookmark: {
                        try? feedManager?.toggleReadLater(article)
                        UISelectionFeedbackGenerator().selectionChanged()
                    },
                    onToggleSummary: { toggleSummaryCard() },
                    menuContent: { overflowMenuItems }
                )
                .padding(.top, 6)
            }

            // Toast (download / copy)
            if showDownloadToast {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: downloadToastMessage.contains("fehlgeschlagen") ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(downloadToastMessage.contains("fehlgeschlagen") ? .red : .green)
                        Text(downloadToastMessage)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .waveLiquidGlass(tier: .control, shape: Capsule())
                    .waveGlassMorphID("reader.downloadToast", in: readerGlassNamespace)
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
                    .padding(.bottom, 100)
                    .waveReservedRegionClearance()
                    .animation(DesignTokens.LiquidGlass.iconSwapAnimation, value: downloadToastMessage)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            #if DEBUG
            // Off by default — opt in via Xcode scheme launch argument
            // `WAVE_READER_DIAGNOSTICS` when investigating extraction
            // issues. Stays compiled out of Release/TestFlight builds.
            if ProcessInfo.processInfo.arguments.contains("WAVE_READER_DIAGNOSTICS") {
                ReaderDiagnosticsDebugView(snapshot: readerDiagnosticsSnapshot)
                    .padding(.trailing, DesignTokens.Spacing.lg)
                    .padding(.bottom, showDownloadToast ? 156 : 92)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            #endif
        }
        .coordinateSpace(.named(ReaderHeroPolicy.readerSpace))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!showsBackButton)
        // iOS 26+: the system bar's own scroll-edge effect keeps text from
        // showing through it; hiding its background would switch that off.
        .toolbarBackground(usesSystemReaderBars ? .automatic : .hidden, for: .navigationBar)
        .toolbar(hasHero && !usesSystemReaderBars ? .hidden : .visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        // Hiding the navigation bar (above) also disables UIKit's
        // interactive pop gesture, leaving users no way to swipe back
        // when a hero is shown. This bridge re-installs the gesture —
        // only when back chrome is meaningful (not iPad three-column detail).
        .background {
            if showsBackButton {
                InteractivePopGestureRescue()
            }
        }
        .translationPresentation(isPresented: $showTranslation, text: articleTextForTranslation)
        .toolbar {
            if #available(iOS 26.0, *) {
                readerBottomBar
            }
            if !hasHero || usesSystemReaderBars {
                ToolbarItem(id: "reader.readLater", placement: .primaryAction) {
                    Button {
                        try? feedManager?.toggleReadLater(article)
                    } label: {
                        Label {
                            Text(
                                article.isReadLater
                                    ? String(localized: "Von Später lesen entfernen")
                                    : String(localized: "Für später speichern")
                            )
                        } icon: {
                            Image(systemName: article.isReadLater ? "bookmark.fill" : "bookmark")
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .keyboardShortcut("l", modifiers: [])
                    .accessibilityLabel(article.isReadLater ? "Von Später lesen entfernen" : "Für später speichern")
                }

                ToolbarItem(id: "reader.summary", placement: .primaryAction) {
                    Button {
                        toggleSummaryCard()
                    } label: {
                        Label {
                            Text(
                                showSummaryCard
                                    ? String(localized: "Zusammenfassung ausblenden")
                                    : String(localized: "Zusammenfassung anzeigen")
                            )
                        } icon: {
                            Image(systemName: showSummaryCard ? "sparkles.rectangle.stack.fill" : "sparkles")
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .accessibilityLabel(
                        showSummaryCard
                            ? String(localized: "Zusammenfassung ausblenden")
                            : String(localized: "Zusammenfassung anzeigen")
                    )
                    .accessibilityAddTraits(showSummaryCard ? .isSelected : [])
                }

                ToolbarItem(id: "reader.menu", placement: .primaryAction) {
                    Menu {
                        overflowMenuItems
                    } label: {
                        Label {
                            Text(String(localized: "Weitere Optionen"))
                        } icon: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                    .accessibilityLabel(String(localized: "Weitere Optionen"))
                }
            }
        }
        .onAppear {
            setTabBarVisibility(false)

            if readerOpenSignpostState == nil {
                let signpostID = PerformanceSignpost.signposter.makeSignpostID()
                readerOpenSignpostState = PerformanceSignpost.signposter.beginInterval(
                    "ReaderOpen",
                    id: signpostID
                )
            }

            if feedManager == nil {
                feedManager = FeedManager(modelContext: modelContext)
            }
            if offlineManager == nil {
                offlineManager = OfflineManager(modelContext: modelContext)
            }
            if !article.isRead {
                try? feedManager?.markAsRead(article)
            }
            // Load saved reading progress
            loadReadingProgress()

            // Cache source label once — avoids O(n) dict rebuild per scroll frame.
            cachedSourceLabel = article.feedID.flatMap { id in
                feeds.first(where: { $0.id == id })?.title
            }

            // Auto-show full content if already extracted (large blobs
            // reveal as plain text first; structured parse is deferred).
            if let fullContent = article.fullContent, !fullContent.isEmpty {
                prepareAndRevealFullContent(fullContent)
                endReaderOpenIfNeeded()
            }
            // Auto-extract if feed has autoExtractFullContent enabled
            else if let feed = article.feedID.flatMap({ id in feeds.first(where: { $0.id == id }) }),
                    feed.autoExtractFullContent {
                Task {
                    await extractFullContent()
                }
            } else {
                // Summary / extract-CTA path — body is already interactive.
                endReaderOpenIfNeeded()
            }
            // Auto-upgrade to high-res image if current image is thumbnail
            Task {
                await upgradeToHighResImageIfNeeded()
            }
        }
        .onDisappear {
            setTabBarVisibility(true)
            endReaderOpenIfNeeded()

            // Save reading progress when leaving the view
            saveReadingProgress()

            // Drop in-flight structured parse — result must not land after pop.
            // Invalidate only this Reader's flight so a sibling window's
            // pending parse is unaffected.
            deferredStructuredParseTask?.cancel()
            deferredStructuredParseTask = nil
            let flight = structuredParseFlight
            Task { await flight.invalidate() }
        }
        .onChange(of: article.fullContent) { _, newValue in
            autoRevealFullContentIfNeeded(fullContent: newValue)
        }
        // MARK: - Translation intent route consumption + visibility tracking
        // onAppear: register this article's visibility so that ContentView /
        // iPadContentView can skip a redundant navigation (iPhone path push /
        // iPad column selection) when an intent fires while this view is
        // already on screen in any window.
        // Uses a reference count (registerVisible/unregisterVisible) so that
        // two scenes showing the same article stay correctly registered when
        // one of them closes — a plain Set would remove the entry on the first
        // onDisappear even though the other window still shows the article.
        // onDisappear fires when the view is popped, not when another view
        // covers it.
        // Load-bearing assumption: app backgrounding does NOT call onDisappear,
        // so counts stay accurate across background/foreground —
        // shouldNavigate() relies on this to skip duplicate pushes.
        .onAppear {
            routeCenter.registerVisible(article.id)
            if continuityToken == nil {
                continuityToken = layoutContinuity?.readerAppeared(article.id)
            }
            consumeTranslationRouteIfNeeded()
        }
        .onDisappear {
            routeCenter.unregisterVisible(article.id)
            if let continuityToken {
                layoutContinuity?.readerDisappeared(continuityToken)
                self.continuityToken = nil
            }
            considerReviewPrompt()
        }
        .onChange(of: routeCenter.pendingArticleRoute) { _, _ in
            consumeTranslationRouteIfNeeded()
        }
        #if DEBUG
        .onAppear {
            logReaderDiagnostics(readerDiagnosticsSnapshot)
        }
        .onChange(of: readerDiagnosticsSnapshot.logMessage) { _, _ in
            logReaderDiagnostics(readerDiagnosticsSnapshot)
        }
        #endif
    }

    /// Asks for an App Store rating once the reader has closed, never while
    /// any reader is open (see `ReviewPromptCoordinator.promptAfterReaderClosed`).
    private func considerReviewPrompt() {
        let context = modelContext
        let requestReview = requestReview
        let routeCenter = routeCenter
        Task {
            await ReviewPromptCoordinator.promptAfterReaderClosed(
                visibleArticleIDs: { routeCenter.visibleArticleIDs },
                claim: { ReviewPromptCoordinator.claimPromptIfEligible(modelContext: context) },
                request: { requestReview() }
            )
        }
    }
}

// MARK: - Scroll edge effect (iOS 26+, B-079)

/// Text fades softly under the top and bottom system bars instead of running
/// sharp through their buttons. Without it the reader had no edge effect at
/// all (as Home before B-051). The top effect stays off while the hero photo
/// sits under the bar, where it would only veil the image.
private struct ReaderScrollEdgeEffect: ViewModifier {
    let hidesTop: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
                .scrollEdgeEffectHidden(hidesTop, for: .top)
        } else {
            content
        }
    }
}

// MARK: - Progress Bar Overlay (scroll-state isolated)

/// Renders the thin reading-progress bar at the top of the Reader.
/// Isolated into its own view so writes to `scrollState` (60–120 Hz)
/// only re-evaluate this tiny view — not the full `ReaderView` body.
private struct ReaderProgressOverlay: View {
    let scrollState: ReaderScrollState
    let showFullContent: Bool
    let tint: Color
    @Binding var lastScrollBucket: Int

    var body: some View {
        let progress = scrollState.readingProgress
        ZStack(alignment: .top) {
            if showFullContent && progress > 0 {
                ReaderProgressBar(progress: progress, tint: tint)
                    .ignoresSafeArea(edges: .top)
            }
        }
        .onChange(of: scrollState.readingProgress) { _, newProgress in
            let bucket = min(10, Int(newProgress * 10))
            guard bucket > 0, bucket != lastScrollBucket else { return }
            lastScrollBucket = bucket
            PerformanceSignpost.emitReaderScrollBucket(bucket)
        }
    }
}

#if DEBUG
// MARK: - Seamless Reader Previews

@MainActor
private func makeSeamlessReaderPreview() -> some View {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: Article.self, RSSFeed.self, configurations: config)

    let article = Article(
        guid: "preview-seamless-1",
        title: "Good Luck, Have Fun, Don't Die is a rollicking parable about this moment in tech",
        author: "Charles Pulliam-Moore",
        publishedAt: .now,
        url: URL(string: "https://www.theverge.com/example")!,
        summary: """
        We are all guilty of pulling out our phones and doomscrolling through stressful headlines or \
        mindnumbing videos when we should be doing anything else. We know it's bad, but we still do it \
        because it's hard to resist when much of our time is spent living and working on our devices.
        """
    )
    article.imageURL = URL(string: "https://picsum.photos/seed/wave-reader/800/480")
    article.estimatedReadingMinutes = 5
    container.mainContext.insert(article)

    return NavigationStack {
        ReaderView(article: article)
    }
    .modelContainer(container)
}

#Preview("Reader – Seamless (Light)") {
    makeSeamlessReaderPreview()
        .preferredColorScheme(.light)
}

#Preview("Reader – Seamless (Dark)") {
    makeSeamlessReaderPreview()
        .preferredColorScheme(.dark)
}
#endif
