import SwiftUI

/// What Home shows when its article list is empty.
struct HomeEmptyState: View {
    let isSeedingInitialFeeds: Bool
    let readFilter: HomeReadFilter
    let fontFamily: ReaderFontFamily

    var body: some View {
        VStack(spacing: 16) {
            if isSeedingInitialFeeds {
                ProgressView()
                    .controlSize(.large)
                Text("Deine Feeds werden geladen…", comment: "Home empty state right after onboarding, while the chosen feeds are still being fetched.")
                    .chromeFont(fontFamily, size: 15)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            } else if readFilter == .unread {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                Text("Alles erledigt!")
                    .chromeFont(fontFamily, size: 20, weight: .semibold)
                Text("Keine ungelesenen Artikel. Ziehe zum Aktualisieren oder schaue später vorbei.")
                    .chromeFont(fontFamily, size: 15)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 48))
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                    .accessibilityHidden(true)
                Text("Keine Artikel gefunden")
                    .chromeFont(fontFamily, size: 20, weight: .semibold)
                Text("Passe den Feed-Filter an und versuche es erneut.")
                    .chromeFont(fontFamily, size: 15)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 60)
        .frame(maxWidth: .infinity)
    }
}
