import SwiftUI

// MARK: - Isolated reading-time row

/// Renders the "N min" / "N min · noch" row in the no-hero header.
/// Extracted into its own `View` struct so `scrollState` reads (60 Hz)
/// only re-evaluate this small row — not `noHeroHeader` or `ReaderView.body`.
private struct ReaderReadingTimeRow: View {
    let scrollState: ReaderScrollState
    let totalMinutes: Int
    let theme: ReadingTheme

    private var liveMinutesRemaining: Int? {
        // Use stored estimated minutes × progress — never re-tokenize the
        // fullContent blob on every scroll tick (100 KB seed hang).
        let progress = scrollState.readingProgress
        let remaining = Double(totalMinutes) * (1 - progress)
        return max(0, Int(remaining.rounded()))
    }

    var body: some View {
        let progress = scrollState.readingProgress
        HStack(spacing: 4) {
            Image(systemName: "clock")
                .font(.caption2)
            if let minutesLeft = liveMinutesRemaining,
               progress > 0.05,
               minutesLeft > 0,
               minutesLeft < totalMinutes {
                Text("\(minutesLeft) Min.")
                Text(verbatim: "·").foregroundStyle(.tertiary)
                Text(String(localized: "noch")).foregroundStyle(.tertiary)
            } else {
                Text("\(totalMinutes) Min.")
            }
        }
        .font(.subheadline)
        .foregroundStyle(theme.secondaryTextColor)
    }
}

/// Cinematic-redesign subviews lifted out of `ReaderView` body for
/// readability — audit Architecture finding "ReaderView weiter
/// zerlegen in state model / actions / presentation sections".
///
/// Same-module extension: every `@State` / `@AppStorage` / property
/// of the parent struct is reachable here. SwiftUI's
/// `@ViewBuilder`-decorated computed properties don't break across
/// extension boundaries because the type is the same `ReaderView`
/// the body lives on.
extension ReaderView {

    // MARK: - No-hero header (article-card layout used when imageURL is nil)

    var noHeroHeader: some View {
        let _ = dynamicTypeSize
        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text(ArticleExtractor.decodeHTMLEntities(article.title))
                .font(fontFamily.scaledHeadingFont(size: 24))
                .foregroundStyle(readingTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)

            if let readingTime = article.estimatedReadingMinutes {
                // Isolated subview so that 60-Hz scroll state updates
                // only re-evaluate this row, not the whole header or body.
                ReaderReadingTimeRow(
                    scrollState: scrollState,
                    totalMinutes: readingTime,
                    theme: readingTheme
                )
            }
        }
    }

    // MARK: - Article body (structured / plain / preview / fallback dispatch)

    @ViewBuilder
    var articleBody: some View {
        let _ = dynamicTypeSize
        if showFullContent, let fullContent = article.fullContent {
            switch contentMode(for: article, fallbackContent: fullContent, blocks: contentBlocks) {
            case .structured:
                ArticleContentView(blocks: contentBlocks)
            case .plainText, .degradedFallback:
                ReaderPlainTextBody(
                    text: ArticleExtractor.decodeHTMLEntities(fullContent),
                    font: fontFamily.scaledBodyFont(size: fontSize),
                    textColor: readingTheme.textColor,
                    lineSpacing: ReaderFontFamily.scaledPointSize(lineSpacing)
                )
            case .previewOnly:
                // `.previewOnly` is the policy's signal that the
                // extracted body is mostly chrome (paywall +
                // suspicious phrases). Show the feed-provided
                // summary instead so the user sees actual prose,
                // not a newsletter signup wall.
                summaryFallbackBody
            }
        } else {
            summaryFallbackBody
        }
    }

    // MARK: - Summary fallback body (used when no full content, or .previewOnly)

    @ViewBuilder
    var summaryFallbackBody: some View {
        if let summary = article.summary {
            let truncated = summary.count > 500 ? String(summary.prefix(500)) + "..." : summary
            Text(ArticleExtractor.decodeHTMLEntities(truncated))
                .font(fontFamily.scaledBodyFont(size: fontSize))
                .foregroundStyle(readingTheme.textColor)
                .lineSpacing(ReaderFontFamily.scaledPointSize(lineSpacing))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Extract / show / hide full-content action card

    @ViewBuilder
    var extractActionView: some View {
        if !showFullContent {
            if let fullContent = article.fullContent, !fullContent.isEmpty {
                ExtractFulltextCard(
                    domain: domainLabel,
                    isExtracting: false,
                    theme: readingTheme,
                    action: {
                        _ = fullContent
                        withAnimation(DesignTokens.Animation.spring) {
                            showFullContent = true
                        }
                    }
                )
                .waveGlassMorphID("reader.toggleContentButton", in: readerGlassNamespace)
            } else if let extractionError = article.extractionError, extractionError != .none {
                if extractionError == .insufficientContent,
                   VideoArticleHeuristic.isLikelyVideo(
                       title: article.title,
                       url: article.url,
                       contentBlocks: contentBlocks
                   ) {
                    VideoArticleFallbackView(
                        imageURL: article.imageURL,
                        domain: domainLabel,
                        theme: readingTheme,
                        onRetry: { Task { await extractFullContent() } },
                        onOpenBrowser: { UIApplication.shared.open(article.url) }
                    )
                    .waveGlassMorphID("reader.videoFallback", in: readerGlassNamespace)
                } else {
                    ExtractionErrorView(
                        error: extractionError,
                        onRetry: { Task { await extractFullContent() } },
                        onOpenBrowser: { UIApplication.shared.open(article.url) }
                    )
                    .waveGlassMorphID("reader.extractionError", in: readerGlassNamespace)
                }
            } else {
                ExtractFulltextCard(
                    domain: domainLabel,
                    isExtracting: isExtractingContent,
                    theme: readingTheme,
                    action: { Task { await extractFullContent() } }
                )
                .waveGlassMorphID("reader.extractButton", in: readerGlassNamespace)
            }
        } else {
            Button {
                withAnimation(DesignTokens.Animation.spring) {
                    showFullContent = false
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.below.ecg")
                    Text(String(localized: "Zusammenfassung anzeigen"))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(readingTheme.accentColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .waveGlassMorphID("reader.summaryButton", in: readerGlassNamespace)
        }
    }

    // MARK: - Bottom bar (iOS 26+, B-079)

    /// Share, copy link and favorite within thumb reach. Replaces the share
    /// pill and the two pills under the meta row on iOS 26+.
    @available(iOS 26.0, *)
    @ToolbarContentBuilder
    var readerBottomBar: some ToolbarContent {
        ToolbarItem(placement: .bottomBar) {
            ShareLink(item: article.url, subject: Text(article.title)) {
                Label(String(localized: "Teilen"), systemImage: "square.and.arrow.up")
            }
        }
        ToolbarSpacer(.flexible, placement: .bottomBar)
        ToolbarItemGroup(placement: .bottomBar) {
            Button {
                copyArticleLink()
            } label: {
                Label(String(localized: "Link kopieren"), systemImage: "doc.on.doc")
            }
            Button {
                try? feedManager?.toggleStar(article)
            } label: {
                Label {
                    Text(
                        article.isStarred
                            ? String(localized: "Favorit entfernen")
                            : String(localized: "Favorit hinzufügen")
                    )
                } icon: {
                    Image(systemName: article.isStarred ? "star.fill" : "star")
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .accessibilityAddTraits(article.isStarred ? .isSelected : [])
        }
    }

    // MARK: - Overflow menu (the "…" toolbar action)

    @ViewBuilder
    var overflowMenuItems: some View {
        // iOS 26+: share and favorite already sit in the bottom bar.
        if !usesSystemReaderBars {
            ShareLink(item: article.url) {
                Label(String(localized: "Teilen"), systemImage: "square.and.arrow.up")
            }
            Button {
                try? feedManager?.toggleStar(article)
            } label: {
                Label(
                    article.isStarred
                        ? String(localized: "Favorit entfernen")
                        : String(localized: "Favorit hinzufügen"),
                    systemImage: article.isStarred ? "star.slash" : "star.fill"
                )
            }
        }
        Button {
            showTranslation = true
        } label: {
            Label(String(localized: "Übersetzen"), systemImage: "translate")
        }
        Divider()
        Button {
            Task { await downloadArticle() }
        } label: {
            if isDownloading {
                Label(String(localized: "Lädt herunter..."), systemImage: "arrow.down.circle")
            } else {
                Label(
                    article.isDownloaded
                        ? String(localized: "Heruntergeladen")
                        : String(localized: "Für offline herunterladen"),
                    systemImage: article.isDownloaded ? "arrow.down.circle.fill" : "arrow.down.circle"
                )
            }
        }
        .disabled(isDownloading || article.isDownloaded)
        Button {
            UIApplication.shared.open(article.url)
        } label: {
            Label(String(localized: "Im Browser öffnen"), systemImage: "safari")
        }
        // iOS 26+: copy link sits in the bottom bar.
        if !usesSystemReaderBars {
            Button {
                copyArticleLink()
            } label: {
                Label(String(localized: "Link kopieren"), systemImage: "doc.on.doc")
            }
        }
    }
}
