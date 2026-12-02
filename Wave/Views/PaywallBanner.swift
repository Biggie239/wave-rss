import SwiftUI

/// Inline banner rendered above an article body when the extracted
/// content is paywalled. Surfaces the publisher's gating to the reader
/// instead of letting them bounce off a half-empty article without
/// understanding why, and offers a single legitimate action: open the
/// publisher's page in Safari where their existing subscription /
/// metering can authenticate the reader.
///
/// Detection only — no bypass. The "in Safari öffnen" CTA opens the
/// page with `UIApplication.shared.open`, identical to the existing
/// link-tap pattern used by ContentBlockView's YouTube / Tweet / Vimeo
/// cards, so Safari's own Reader-mode prompt can take over from there.
struct PaywallBanner: View {
    let status: PaywallStatus
    let articleURL: URL
    let theme: ReadingTheme

    private var iconSystemName: String {
        switch status {
        case .hard: return "lock.doc.fill"
        case .soft: return "lock.open.fill"
        case .free: return ""
        }
    }

    private var title: String {
        switch status {
        case .hard:
            return String(localized: "Paywall erkannt")
        case .soft:
            return String(localized: "Eingeschränkter Zugriff")
        case .free:
            return ""
        }
    }

    private var description: String {
        switch status {
        case .hard:
            return String(localized: "Dieser Artikel ist hinter einer Paywall. Was verfügbar ist, zeigen wir unten — für die Vollversion in Safari öffnen.")
        case .soft:
            return String(localized: "Der Rest dieses Artikels könnte ein Abo erfordern. In Safari öffnen, um die Vollversion zu lesen.")
        case .free:
            return ""
        }
    }

    var body: some View {
        if case .free = status {
            EmptyView()
        } else {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: iconSystemName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(theme.accentColor)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.textColor)

                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(theme.secondaryTextColor)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        UIApplication.shared.open(articleURL)
                    } label: {
                        HStack(spacing: 4) {
                            Text(String(localized: "In Safari öffnen"))
                                .font(.footnote.weight(.medium))
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(theme.accentColor)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                    .fill(theme.codeBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                    .strokeBorder(theme.accentColor.opacity(0.25), lineWidth: 1)
            )
        }
    }
}
