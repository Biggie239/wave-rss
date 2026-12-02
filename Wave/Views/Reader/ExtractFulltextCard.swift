import SwiftUI

/// Card-style "Vollständigen Artikel lesen" CTA.
/// Used when only a snippet is shown and the full text can be extracted.
struct ExtractFulltextCard: View {
    let domain: String?
    let isExtracting: Bool
    let theme: ReadingTheme
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconTileSize: CGFloat = 40

    private var background: Color {
        theme.isDark
            ? theme.accentColor.opacity(0.18)
            : Color(hex: "FFF3E6")
    }

    private var borderColor: Color {
        theme.accentColor.opacity(0.25)
    }

    private var subtitle: String {
        if let domain, !domain.isEmpty {
            return String(localized: "Volltext aus \(domain) extrahieren")
        }
        return String(localized: "Volltext extrahieren")
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                iconTile
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Vollständigen Artikel lesen"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(isExtracting ? String(localized: "Extrahiere…") : subtitle)
                        .font(.caption)
                        .foregroundStyle(theme.secondaryTextColor)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accentColor)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isExtracting)
        .accessibilityLabel(String(localized: "Vollständigen Artikel lesen"))
    }

    private var iconTile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.accentColor)
                .frame(width: iconTileSize, height: iconTileSize)
            if isExtracting {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
            } else {
                Image(systemName: "doc.text")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
            }
        }
        .accessibilityHidden(true)
    }
}
