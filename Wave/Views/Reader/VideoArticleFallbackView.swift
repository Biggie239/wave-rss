import SwiftUI

/// Reader-side fallback for video-only articles. Replaces the generic
/// `ExtractionErrorView` ("Inhalt zu kurz") whenever extraction fails
/// with `.insufficientContent` *and* `VideoArticleHeuristic` flags the
/// article as video-likely. Shows a thumbnail + clear "Video-Artikel"
/// messaging + prominent "In Safari öffnen" CTA so the user
/// understands the post lives elsewhere instead of seeing a generic
/// extraction-failure error.
struct VideoArticleFallbackView: View {
    let imageURL: URL?
    let domain: String?
    let theme: ReadingTheme
    var onRetry: (() -> Void)?
    var onOpenBrowser: () -> Void

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            heroBlock

            VStack(spacing: DesignTokens.Spacing.sm) {
                Text(String(localized: "Video-Artikel"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(theme.textColor)

                Text(description)
                    .font(.body)
                    .foregroundStyle(theme.secondaryTextColor)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: DesignTokens.Spacing.sm) {
                GlassButton(
                    String(localized: "In Safari öffnen"),
                    icon: "safari",
                    style: .primary
                ) {
                    onOpenBrowser()
                }

                if let onRetry {
                    Button(action: onRetry) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.footnote)
                            Text(String(localized: "Erneut versuchen"))
                                .font(.subheadline)
                        }
                        .foregroundStyle(theme.secondaryTextColor)
                    }
                    .padding(.top, DesignTokens.Spacing.xs)
                }
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(maxWidth: .infinity)
        .waveLiquidGlass(
            tier: .container,
            shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg)
        )
    }

    // MARK: - Hero

    @ViewBuilder
    private var heroBlock: some View {
        if let imageURL {
            ZStack {
                AsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty, .failure:
                        theme.codeBackground
                    @unknown default:
                        theme.codeBackground
                    }
                }
                .clipped()

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.35)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .frame(width: 64, height: 64)
                    Image(systemName: "play.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(theme.accentColor)
                        .offset(x: 2)
                }
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous))
        } else {
            ZStack {
                Circle()
                    .fill(theme.accentColor.opacity(0.15))
                    .frame(width: 80, height: 80)
                Image(systemName: "play.rectangle.fill")
                    .font(.title.weight(.medium))
                    .foregroundStyle(theme.accentColor)
            }
        }
    }

    private var description: String {
        if let domain, !domain.isEmpty {
            return String(
                localized:
                "Dieser Beitrag besteht hauptsächlich aus einem Video. Öffne ihn auf \(domain), um ihn abzuspielen."
            )
        }
        return String(
            localized:
            "Dieser Beitrag besteht hauptsächlich aus einem Video. Öffne ihn in Safari, um ihn abzuspielen."
        )
    }
}
