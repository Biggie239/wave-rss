import SwiftUI

struct ICloudSyncSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            // Title matches Account-Status / Apple Account / Datenverwaltung
            // (plain label, not a separate visual language).
            Text("Sync-Umfang")
                .font(DesignTokens.Typography.label)

            Text("Mit Apple-Verknüpfung synchronisiert Wave Feeds, Ordner sowie Anzeigename und Profilbild über iCloud.")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            // Same vertical rhythm for sync and local chips (B-005 review).
            VStack(spacing: DesignTokens.Spacing.xs) {
                SyncDataItem(icon: "newspaper.fill", label: "Feeds")
                SyncDataItem(icon: "folder.fill", label: "Ordner")
                SyncDataItem(icon: "person.crop.circle", label: "Anzeigename & Profilbild")
            }

            Text("Artikel, Lesefortschritt und Einstellungen bleiben lokal auf diesem Gerät.")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: DesignTokens.Spacing.xs) {
                SyncDataItem(icon: "doc.text", label: "Artikel")
                SyncDataItem(icon: "bookmark", label: "Lesefortschritt (Scroll-Positionen)")
                SyncDataItem(icon: "slider.horizontal.3", label: "Einstellungen & Onboarding")
            }
        }
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: false)
        .accessibilityElement(children: .contain)
    }
}
