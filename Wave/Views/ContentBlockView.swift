import SwiftUI

/// Renders a single ContentBlock with appropriate styling based on block type, density, theme, and font
struct ContentBlockView: View {
    let block: ContentBlock
    let density: ReaderDensity
    let fontSize: CGFloat
    let theme: ReadingTheme
    let fontFamily: ReaderFontFamily
    /// Phase 4b4: when true, applies a drop-cap to the leading character.
    /// Set by the parent `ArticleContentView` only on the article's first
    /// paragraph, and only when the reader's drop-cap setting is on.
    var applyDropCap: Bool = false
    /// Observed so live Dynamic Type category changes re-render scaled fonts/spacing.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Design font size after Dynamic Type — for spacing/CSS-adjacent layout only.
    /// Text itself goes through `scaledBodyFont`/`scaledHeadingFont`.
    private var layoutFontSize: CGFloat {
        _ = dynamicTypeSize
        return ReaderFontFamily.scaledPointSize(fontSize)
    }

    var body: some View {
        Group {
            switch block {
            case .paragraph(let attributedText):
                Text(styledText(paragraphText(attributedText)))
                    .font(fontFamily.scaledBodyFont(size: fontSize))
                    .foregroundStyle(theme.textColor)
                    .lineSpacing(layoutFontSize * (density.lineHeight - 1))
                    .textSelection(.enabled)
                    .tint(theme.linkColor)
                    .frame(maxWidth: .infinity, alignment: .leading)

            case .heading(let level, let attributedText):
                Text(styledText(attributedText))
                    .font(fontFamily.scaledHeadingFont(size: headingSize(for: level)))
                    .foregroundStyle(theme.textColor)
                    .textSelection(.enabled)
                    .tint(theme.linkColor)
                    .frame(maxWidth: .infinity, alignment: .leading)

            case .blockquote(let attributedText):
                if PullQuoteHeuristic.isPullQuote(String(attributedText.characters)) {
                    // Magazine-style pull-quote: short, centered, italic,
                    // larger than body text, no left border. Rule rather
                    // than indent gives it the visual emphasis the
                    // publisher intended.
                    VStack(spacing: layoutFontSize * 0.5) {
                        Rectangle()
                            .fill(theme.accentColor)
                            .frame(width: layoutFontSize * 2.5, height: 2)
                        Text(styledText(attributedText))
                            .font(fontFamily.scaledHeadingFont(size: fontSize * 1.35).italic())
                            .foregroundStyle(theme.textColor)
                            .multilineTextAlignment(.center)
                            .lineSpacing(layoutFontSize * 0.35)
                            .textSelection(.enabled)
                            .tint(theme.linkColor)
                        Rectangle()
                            .fill(theme.accentColor)
                            .frame(width: layoutFontSize * 2.5, height: 2)
                    }
                    .padding(.horizontal, layoutFontSize * 1.2)
                    .padding(.vertical, layoutFontSize * 0.6)
                    .frame(maxWidth: .infinity)
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(theme.blockquoteBorder)
                            .frame(width: 3)

                        VStack(alignment: .leading, spacing: layoutFontSize * 0.45) {
                            Text(styledText(attributedText))
                                .font(fontFamily.scaledBodyFont(size: fontSize))
                                .foregroundStyle(theme.secondaryTextColor)
                                .lineSpacing(layoutFontSize * (density.lineHeight - 1))
                                .textSelection(.enabled)
                                .tint(theme.linkColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.leading, ReaderSpacing.Special.blockquoteInset)
                        .padding(.vertical, 4)
                    }
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm, style: .continuous)
                            .fill(theme.codeBackground.opacity(0.35))
                    )
                }

            case .bulletList(let items):
                VStack(alignment: .leading, spacing: ReaderSpacing.Special.listItemGap) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: "•")
                                .foregroundStyle(theme.secondaryTextColor)
                                .font(fontFamily.scaledBodyFont(size: fontSize))
                                .frame(width: 12, alignment: .leading)

                            Text(styledText(item))
                                .font(fontFamily.scaledBodyFont(size: fontSize))
                                .foregroundStyle(theme.textColor)
                                .lineSpacing(layoutFontSize * (density.lineHeight - 1))
                                .textSelection(.enabled)
                                .tint(theme.linkColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

            case .numberedList(let items):
                VStack(alignment: .leading, spacing: ReaderSpacing.Special.listItemGap) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: "\(index + 1).")
                                .foregroundStyle(theme.secondaryTextColor)
                                .font(fontFamily.scaledBodyFont(size: fontSize, weight: .medium))
                                .frame(width: 24, alignment: .trailing)

                            Text(styledText(item))
                                .font(fontFamily.scaledBodyFont(size: fontSize))
                                .foregroundStyle(theme.textColor)
                                .lineSpacing(layoutFontSize * (density.lineHeight - 1))
                                .textSelection(.enabled)
                                .tint(theme.linkColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

            case .image(let url, let caption):
                ImageBlockView(
                    url: url,
                    caption: caption,
                    theme: theme,
                    fontFamily: fontFamily,
                    fontSize: fontSize
                )

            case .codeBlock(let code):
                Text(code)
                    .font(fontFamily.scaledBodyFont(size: fontSize - 1))
                    .foregroundStyle(theme.textColor)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                            .fill(theme.codeBackground)
                    )

            case .horizontalRule:
                theme.dividerColor
                    .frame(height: 1)
                    .padding(.vertical, density.blockSpacing / 2)

            case .table(let headers, let rows):
                if block.requiresWebView {
                    TableWebContentBlock(
                        headers: headers,
                        rows: rows,
                        theme: theme,
                        fontFamily: fontFamily,
                        fontSize: fontSize,
                        lineHeight: density.lineHeight
                    )
                } else {
                    NativeTableView(
                        headers: headers,
                        rows: rows,
                        theme: theme,
                        fontFamily: fontFamily,
                        fontSize: fontSize
                    )
                }

            case .video(let url, _):
                VideoBlockView(url: url, theme: theme)

            case .embed(let html, let estimatedHeight):
                switch EmbedReplacer.classify(html) {
                case .youtube(let videoID):
                    YouTubePreviewCard(videoID: videoID, theme: theme)
                case .tweet(let statusID, let username):
                    TweetPreviewCard(statusID: statusID, username: username, theme: theme)
                case .vimeo(let videoID):
                    VimeoPreviewCard(videoID: videoID, theme: theme)
                case .unsupported:
                    WebContentBlockHost(
                        html: html,
                        estimatedHeight: estimatedHeight,
                        theme: theme,
                        fontFamily: fontFamily,
                        fontSize: fontSize,
                        lineHeight: density.lineHeight
                    )
                }
            }
        }
    }

    /// Calculate heading size based on level using consistent ratios from ReaderPreset
    private func headingSize(for level: Int) -> CGFloat {
        switch level {
        case 1: return fontSize * ReaderPreset.h1Scale
        case 2: return fontSize * ReaderPreset.h2Scale
        case 3: return fontSize * ReaderPreset.h3Scale
        case 4: return fontSize * ReaderPreset.h4Scale
        default: return fontSize
        }
    }

    /// Applies render-time sanitisation for paragraph-like AttributedString content.
    /// Applies the drop-cap glyph treatment to the article's first
    /// paragraph when `applyDropCap` is set; otherwise returns the input
    /// unchanged. Lives next to `styledText` so the two paragraph
    /// transformations chain cleanly without duplicating the AttributedString
    /// run iteration.
    private func paragraphText(_ text: AttributedString) -> AttributedString {
        guard applyDropCap else { return text }
        return DropCapStyler.applied(
            to: text,
            baseFontSize: fontSize,
            accentColor: theme.accentColor
        )
    }

    private func styledText(_ text: AttributedString) -> AttributedString {
        var attributed = text

        for run in attributed.runs {
            if attributed[run.range].link == nil {
                attributed[run.range].foregroundColor = nil
                attributed[run.range].backgroundColor = nil
            }

            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attributed[run.range].font = ReaderFontFamily.sfMono.scaledBodyFont(
                    size: fontSize * 0.88,
                    relativeTo: .body
                )
                attributed[run.range].foregroundColor = theme.textColor
                attributed[run.range].backgroundColor = theme.codeBackground
            }
        }

        return attributed
    }
}

// MARK: - Web Content Host

private struct WebContentBlockHost: View {
    let html: String
    let estimatedHeight: CGFloat
    let theme: ReadingTheme
    let fontFamily: ReaderFontFamily
    let fontSize: CGFloat
    let lineHeight: CGFloat

    @State private var measuredHeight: CGFloat = 0

    var body: some View {
        let targetHeight = max(estimatedHeight, measuredHeight)

        WebContentBlockView(
            html: html,
            estimatedHeight: estimatedHeight,
            theme: theme,
            fontFamily: fontFamily,
            fontSize: ReaderFontFamily.scaledPointSize(fontSize),
            lineHeight: lineHeight,
            contentHeight: $measuredHeight
        )
        .frame(height: targetHeight)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous))
    }
}

// MARK: - Web Table Block

private struct TableWebContentBlock: View {
    let headers: [String]
    let rows: [[String]]
    let theme: ReadingTheme
    let fontFamily: ReaderFontFamily
    let fontSize: CGFloat
    let lineHeight: CGFloat

    @State private var measuredHeight: CGFloat = 0

    var body: some View {
        let tableHTML = renderedTableHTML
        let targetHeight = max(estimatedHeight, measuredHeight)

        WebContentBlockView(
            html: tableHTML,
            estimatedHeight: estimatedHeight,
            theme: theme,
            fontFamily: fontFamily,
            fontSize: ReaderFontFamily.scaledPointSize(fontSize),
            lineHeight: lineHeight,
            contentHeight: $measuredHeight
        )
        .frame(height: targetHeight)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous))
    }

    private var estimatedHeight: CGFloat {
        CGFloat(max(rows.count, 1)) * (ReaderFontFamily.scaledPointSize(fontSize) * 2.4)
            + (ReaderFontFamily.scaledPointSize(fontSize) * 12)
    }

    private var renderedTableHTML: String {
        var html = "<table>"

        if !headers.isEmpty {
            html += "<thead><tr>"
            for header in headers {
                html += "<th>\(escapeHTML(header))</th>"
            }
            html += "</tr></thead>"
        }

        html += "<tbody>"
        for row in rows {
            html += "<tr>"
            for cell in row {
                html += "<td>\(escapeHTML(cell))</td>"
            }
            html += "</tr>"
        }
        html += "</tbody></table>"

        return html
    }

    private func escapeHTML(_ value: String) -> String {
        var escaped = value
        escaped = escaped.replacingOccurrences(of: "&", with: "&amp;")
        escaped = escaped.replacingOccurrences(of: "<", with: "&lt;")
        escaped = escaped.replacingOccurrences(of: ">", with: "&gt;")
        escaped = escaped.replacingOccurrences(of: "\"", with: "&quot;")
        escaped = escaped.replacingOccurrences(of: "'", with: "&#39;")
        return escaped
    }
}

// MARK: - Native Table View

/// Renders a table with headers and rows using theme-aware styling
private struct NativeTableView: View {
    let headers: [String]
    let rows: [[String]]
    let theme: ReadingTheme
    let fontFamily: ReaderFontFamily
    let fontSize: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            if !headers.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { index, header in
                        if index > 0 {
                            theme.dividerColor.frame(width: 1)
                        }
                        Text(header)
                            .font(fontFamily.scaledBodyFont(size: fontSize - 1, weight: .semibold))
                            .foregroundStyle(theme.textColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                }
                .background(theme.codeBackground)

                theme.dividerColor.frame(height: 1)
            }

            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                if rowIndex > 0 {
                    theme.dividerColor.frame(height: 1)
                }
                HStack(spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.offset) { cellIndex, cell in
                        if cellIndex > 0 {
                            theme.dividerColor.frame(width: 1)
                        }
                        Text(cell)
                            .font(fontFamily.scaledBodyFont(size: fontSize - 1))
                            .foregroundStyle(theme.textColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                .stroke(theme.dividerColor, lineWidth: 1)
        )
    }
}

// MARK: - YouTube Preview Card

/// Renders a styled thumbnail card for YouTube embeds, opening in the YouTube app or Safari
private struct YouTubePreviewCard: View {
    let videoID: String
    let theme: ReadingTheme

    private var thumbnailURL: URL? {
        URL(string: "https://img.youtube.com/vi/\(videoID)/hqdefault.jpg")
    }

    private var youtubeURL: URL? {
        URL(string: "https://www.youtube.com/watch?v=\(videoID)")
    }

    var body: some View {
        if let youtubeURL {
            Button {
                UIApplication.shared.open(youtubeURL)
            } label: {
                VStack(spacing: 0) {
                    ZStack {
                        if let thumbnailURL {
                            AsyncImage(url: thumbnailURL) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .aspectRatio(16/9, contentMode: .fill)
                                case .failure:
                                    thumbnailPlaceholder
                                case .empty:
                                    thumbnailPlaceholder
                                        .overlay(ProgressView())
                                @unknown default:
                                    thumbnailPlaceholder
                                }
                            }
                        } else {
                            thumbnailPlaceholder
                        }

                        Image(systemName: "play.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.5), radius: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .aspectRatio(16/9, contentMode: .fit)
                    .clipped()

                    HStack(spacing: 8) {
                        Image(systemName: "play.rectangle.fill")
                            .foregroundStyle(.red)
                        Text(String(localized: "Auf YouTube ansehen"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.textColor)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryTextColor)
                    }
                    .padding(12)
                }
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                        .fill(theme.codeBackground)
                )
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var thumbnailPlaceholder: some View {
        Rectangle()
            .fill(theme.codeBackground)
            .aspectRatio(16/9, contentMode: .fit)
    }
}

// MARK: - Image Block

/// Renders an article image with a tap target that opens
/// `ImageLightboxView` for full-screen pinch-to-zoom inspection. Owns
/// its own sheet state so adding the lightbox doesn't push the giant
/// `ContentBlockView` body switch further into Swift's type-checker
/// complexity limit.
private struct ImageBlockView: View {
    let url: URL
    let caption: String?
    let theme: ReadingTheme
    let fontFamily: ReaderFontFamily
    let fontSize: CGFloat

    @State private var isLightboxPresented = false

    var body: some View {
        VStack(spacing: 8) {
            Button {
                isLightboxPresented = true
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                        .fill(theme.codeBackground)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)

                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous))
                                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                        case .failure:
                            EmptyView()
                        case .empty:
                            ProgressView()
                                .progressViewStyle(.circular)
                        @unknown default:
                            EmptyView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(localized: "Tippen, um das Bild fullscreen zu öffnen"))

            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(fontFamily.scaledBodyFont(size: fontSize - 2))
                    .foregroundStyle(theme.secondaryTextColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $isLightboxPresented) {
            ImageLightboxView(url: url, caption: caption)
        }
    }
}

// MARK: - Tweet Preview Card

/// Inert preview for Twitter / X embeds. Shows the X logo + the tweet's
/// author handle when known, with a tap-to-open CTA. Avoids loading
/// platform.twitter.com's widget JS (cookies, trackers, ~150 KB) until
/// the user opts in. Tap routes to `twitter://status?id=…` first;
/// `https://twitter.com/{user}/status/{id}` is the Safari fallback.
private struct TweetPreviewCard: View {
    let statusID: String
    let username: String?
    let theme: ReadingTheme

    private var statusURL: URL? {
        if let username, !username.isEmpty {
            return URL(string: "https://twitter.com/\(username)/status/\(statusID)")
        }
        return URL(string: "https://twitter.com/i/status/\(statusID)")
    }

    private var deepLinkURL: URL? {
        URL(string: "twitter://status?id=\(statusID)")
    }

    var body: some View {
        Button {
            if let deepLinkURL, UIApplication.shared.canOpenURL(deepLinkURL) {
                UIApplication.shared.open(deepLinkURL)
            } else if let statusURL {
                UIApplication.shared.open(statusURL)
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.black)
                        .frame(width: 36, height: 36)
                    Text("𝕏")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Tweet ansehen"))
                        .font(.body.weight(.medium))
                        .foregroundStyle(theme.textColor)
                    if let username, !username.isEmpty {
                        Text(verbatim: "@\(username)")
                            .font(.subheadline)
                            .foregroundStyle(theme.secondaryTextColor)
                    } else {
                        Text(String(localized: "Auf X öffnen"))
                            .font(.subheadline)
                            .foregroundStyle(theme.secondaryTextColor)
                    }
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.secondaryTextColor)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                    .fill(theme.codeBackground)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Vimeo Preview Card

/// Inert preview for Vimeo embeds. Tap routes to `vimeo://videos/{id}`
/// first, then to `https://vimeo.com/{id}` in Safari. Doesn't fetch the
/// video's oEmbed thumbnail to avoid the extra network round-trip on
/// every reader open — keeps the card consistent with the "no network
/// until tapped" YouTube/Tweet pattern.
private struct VimeoPreviewCard: View {
    let videoID: String
    let theme: ReadingTheme

    private var watchURL: URL? {
        URL(string: "https://vimeo.com/\(videoID)")
    }

    private var deepLinkURL: URL? {
        URL(string: "vimeo://videos/\(videoID)")
    }

    var body: some View {
        Button {
            if let deepLinkURL, UIApplication.shared.canOpenURL(deepLinkURL) {
                UIApplication.shared.open(deepLinkURL)
            } else if let watchURL {
                UIApplication.shared.open(watchURL)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.tv.fill")
                    .font(.title2)
                    .foregroundStyle(Color(red: 0.10, green: 0.49, blue: 0.85))

                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Auf Vimeo ansehen"))
                        .font(.body.weight(.medium))
                        .foregroundStyle(theme.textColor)
                    Text("vimeo.com")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryTextColor)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.secondaryTextColor)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                    .fill(theme.codeBackground)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Video Block View

/// Renders a tappable link to open a video URL externally
private struct VideoBlockView: View {
    let url: URL
    let theme: ReadingTheme

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.title)
                    .foregroundStyle(theme.accentColor)

                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Video abspielen"))
                        .font(.body.weight(.medium))
                        .foregroundStyle(theme.textColor)

                    Text(url.host ?? url.absoluteString)
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryTextColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.secondaryTextColor)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                    .fill(theme.codeBackground)
            )
        }
    }
}

// MARK: - Article Content View (Main Renderer)

/// Renders a collection of ContentBlocks as the full article body
struct ArticleContentView: View {
    let blocks: [ContentBlock]
    @AppStorage("readerDensity") private var density: ReaderDensity = .comfortable
    @AppStorage("readerFontSize") private var fontSize: Double = 17
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var theme: ReadingTheme = .light
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @AppStorage(Constants.UserDefaultsKeys.readerDropCapEnabled) private var dropCapEnabled: Bool = false

    /// Index of the first `.paragraph` block in the article — used to
    /// scope the drop-cap effect to a single paragraph regardless of
    /// whether the article opens with a heading or an image.
    private var firstParagraphIndex: Int? {
        blocks.firstIndex { block in
            if case .paragraph = block { return true }
            return false
        }
    }

    var body: some View {
        // LazyVStack so long structured articles don't lay out every
        // block during aggressive Reader flings (same hang class as
        // giant plain-text Text).
        LazyVStack(alignment: .leading, spacing: 0) {
            // Index + content fingerprint: position alone reuses the wrong
            // subtree when deferred parse swaps block kinds; content-only
            // ids collide for identical paragraphs / multiple HRs.
            ForEach(indexedBlocks) { row in
                ContentBlockView(
                    block: row.block,
                    density: density,
                    fontSize: fontSize,
                    theme: theme,
                    fontFamily: fontFamily,
                    applyDropCap: dropCapEnabled && row.index == firstParagraphIndex
                )

                if row.index < blocks.count - 1 {
                    Spacer()
                        .frame(
                            height: ReaderBlockSpacing.spacingAfter(
                                block: row.block,
                                nextBlock: blocks[row.index + 1],
                                density: density,
                                fontSize: fontSize
                            )
                        )
                }
            }
        }
    }

    private var indexedBlocks: [IndexedContentBlock] {
        blocks.enumerated().map { IndexedContentBlock(index: $0.offset, block: $0.element) }
    }
}

/// Reader list identity: index + content fingerprint.
/// Required for cases like `.horizontalRule` where `ContentBlock.id` is stable
/// but not unique across multiple instances in the same article.
struct IndexedContentBlock: Identifiable {
    let index: Int
    let block: ContentBlock
    var id: String { "\(index)-\(block.id)" }
}

// MARK: - Preview

#Preview("Content Blocks") {
    ScrollView {
        ArticleContentView(blocks: [
            .heading(level: 1, text: AttributedString("Welcome to Wave")),
            .paragraph(AttributedString("This is a sample paragraph showing how content blocks are rendered with proper spacing and typography.")),
            .heading(level: 2, text: AttributedString("Features")),
            .bulletList([
                AttributedString("Rich text formatting with headings"),
                AttributedString("Blockquotes for emphasis"),
                AttributedString("Numbered and bullet lists")
            ]),
            .blockquote(AttributedString("The future of RSS reading is here.")),
            .paragraph(AttributedString("Another paragraph with more content to demonstrate the reading experience.")),
            .horizontalRule,
            .numberedList([
                AttributedString("First step in the process"),
                AttributedString("Second step continues"),
                AttributedString("Final step completes")
            ]),
            .table(
                headers: ["Feature", "Status", "Version"],
                rows: [
                    ["Dark Mode", "Available", "v1.0"],
                    ["iPad Support", "Available", "v2.0"],
                    ["Themes", "New", "v2.0"]
                ]
            ),
            .codeBlock("let theme: ReadingTheme = .sepia"),
            .video(url: URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")!, posterURL: nil),
            .embed(html: "<iframe src='https://example.com'></iframe>", estimatedHeight: 200)
        ])
        .padding()
    }
    .background(DesignTokens.Colors.surfaceSecondary)
}

// MARK: - YouTube Helpers

// Note: extractYouTubeVideoID was inlined into EmbedReplacer (Phase 3c) so
// the embed-classification logic lives in one place. The .embed render
// branch now switches on EmbedReplacer.classify(html) for YouTube,
// Tweet, and Vimeo together.
