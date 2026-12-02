import SwiftUI

/// Two grey pills below the meta row: "Link kopieren" and "Favorit".
/// Toast/feedback handled by the parent.
struct ReaderShareStrip: View {
    let isFavorite: Bool
    let theme: ReadingTheme
    let onCopyLink: () -> Void
    let onToggleFavorite: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var pillFill: Color {
        theme.isDark
            ? Color.white.opacity(0.07)
            : Color(hex: "F2F2F2")
    }

    var body: some View {
        let pills = Group {
            pill(
                label: String(localized: "Link kopieren"),
                systemImage: "doc.on.doc",
                action: onCopyLink
            )

            pill(
                label: String(localized: "Favorit"),
                systemImage: isFavorite ? "star.fill" : "star",
                tint: isFavorite ? DesignTokens.Colors.accent : theme.secondaryTextColor,
                action: onToggleFavorite
            )
        }

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) {
                    pills
                }
            } else {
                HStack(spacing: 10) {
                    pills
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.vertical, 12)
    }

    private func pill(
        label: String,
        systemImage: String,
        tint: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(tint ?? theme.secondaryTextColor)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
            .background(
                Capsule()
                    .fill(pillFill)
            )
        }
        .buttonStyle(.plain)
    }
}
