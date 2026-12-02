import SwiftUI

struct AISummaryCardView: View {
    let article: Article
    let isGenerating: Bool
    let errorMessage: String?
    let onRetry: (() -> Void)?
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var theme: ReadingTheme = .light
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            // Header row
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(theme.accentColor)
                    .accessibilityHidden(true)
                Text("KI-Zusammenfassung")
                    .chromeFont(fontFamily, size: 15, weight: .semibold)
                    .foregroundStyle(theme.textColor)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isRetryAvailable {
                    Button {
                        onRetry?()
                    } label: {
                        Text("Erneut versuchen")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.accentColor)
                    }
                }
            }

            if isGenerating {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(article.fullContent == nil || article.fullContent?.isEmpty == true
                        ? String(localized: "Artikel wird geladen...")
                        : String(localized: "Zusammenfassung wird erstellt..."))
                        .chromeFont(fontFamily, size: 14)
                        .foregroundStyle(theme.secondaryTextColor)
                }
            } else if let short = article.aiSummaryShort {
                // TL;DR
                Text(short)
                    .chromeFont(fontFamily, size: 15)
                    .foregroundStyle(theme.textColor)
                    .lineSpacing(4)

                // Key takeaways
                if let takeaways = article.keyTakeaways, !takeaways.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Wichtigste Punkte")
                            .chromeFont(fontFamily, size: 13, weight: .semibold)
                            .foregroundStyle(theme.secondaryTextColor)
                            .padding(.top, 4)
                        ForEach(Array(takeaways.enumerated()), id: \.offset) { _, takeaway in
                            HStack(alignment: .top, spacing: 8) {
                                Text(verbatim: "\u{2022}")
                                    .foregroundStyle(theme.accentColor)
                                Text(takeaway)
                                    .chromeFont(fontFamily, size: 14)
                                    .foregroundStyle(theme.textColor)
                            }
                        }
                    }
                }
            } else if let errorMessage {
                Text(errorMessage)
                    .chromeFont(fontFamily, size: 14)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !isGenerating, article.aiSummaryShort == nil, errorMessage == nil {
                Text(String(localized: "Noch keine KI-Zusammenfassung vorhanden."))
                    .chromeFont(fontFamily, size: 14)
                    .foregroundStyle(theme.secondaryTextColor)
            }
        }
        .padding(DesignTokens.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                .fill(theme.codeBackground.opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                .stroke(theme.dividerColor.opacity(0.3), lineWidth: 0.5)
        )
    }

    private var isRetryAvailable: Bool {
        onRetry != nil && errorMessage != nil && !isGenerating
    }
}
