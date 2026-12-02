import SwiftUI

/// Author + date · domain on the left, orange "Teilen" pill on the right.
/// Bottom border separates it from the share strip / body.
struct ReaderMetaRow: View {
    let author: String?
    let publishedAt: Date
    let domain: String?
    let articleURL: URL
    let articleTitle: String
    let theme: ReadingTheme
    /// False on iOS 26+, where sharing lives in the reader's bottom bar (B-079).
    var showsSharePill = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.waveAccentFill) private var waveAccentFill

    private var isAccessibilitySize: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        let content = Group {
            if isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    metaText
                    if showsSharePill { sharePill }
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    metaText
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if showsSharePill { sharePill }
                }
            }
        }

        content
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 0.5)
            }
    }

    private var metaText: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let author, !author.isEmpty {
                Text(author)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.textColor)
                    .lineLimit(isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            dateAndDomain
                .font(.caption)
                .foregroundStyle(theme.secondaryTextColor)
        }
    }

    /// Date and domain on one line; when they do not fit, one below the
    /// other. Letting both wrap side by side broke the date in two and
    /// hyphenated the domain ("espndeportes.espn.-com", B-042).
    @ViewBuilder
    private var dateAndDomain: some View {
        if let domain, !domain.isEmpty {
            if isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(publishedAt, style: .date)
                    Text(domain)
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(publishedAt, style: .date)
                        Text(verbatim: "·")
                        Text(domain)
                    }
                    .lineLimit(1)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(publishedAt, style: .date)
                        Text(domain)
                            .truncationMode(.middle)
                    }
                    .lineLimit(1)
                }
            }
        } else {
            Text(publishedAt, style: .date)
        }
    }

    private var sharePill: some View {
        ShareLink(item: articleURL, subject: Text(articleTitle)) {
            HStack(spacing: 6) {
                Image(systemName: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                Text(String(localized: "Teilen"))
                    .font(.subheadline.weight(.bold))
            }
            // White on preset fill ≥4.5:1 (fills stay the dark light-mode tone).
            .foregroundStyle(DesignTokens.Colors.onAccent)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(waveAccentFill)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Teilen"))
    }
}
