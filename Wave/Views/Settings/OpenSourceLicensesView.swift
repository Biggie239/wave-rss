import SwiftUI

/// Settings › Über › Open-Source-Lizenzen: states that Wave itself is open source, links to the
/// public mirror, and shows the license notice of every library shipped in the app (B-090).
struct OpenSourceLicensesView: View {
    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                        Text(verbatim: "Wave")
                            .font(DesignTokens.Typography.label)
                            .fontWeight(.semibold)
                            .accessibilityAddTraits(.isHeader)

                        Text("Wave ist Open Source. Der Quellcode steht unter der GNU General Public License, Version 3 oder neuer (GPL-3.0-or-later). Name und App-Symbol sind davon ausgenommen.")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)

                        Divider()

                        // Same row pattern as the links in Über.
                        Link(destination: OpenSourceLicenses.sourceCodeURL) {
                            HStack {
                                Image(systemName: "chevron.left.forwardslash.chevron.right")
                                    .foregroundStyle(DesignTokens.Colors.accent)
                                    .accessibilityHidden(true)
                                Text("Quellcode auf GitHub")
                                    .font(DesignTokens.Typography.caption)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityHint(Text("Öffnet GitHub im Browser"))
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: false)

                    PolicySection(title: "Verwendete Bibliotheken") {
                        Text("Wave nutzt diese Open-Source-Bibliotheken. Ihre Lizenztexte stehen hier unverändert im englischen Original.")
                    }

                    ForEach(OpenSourceLicenses.all) { license in
                        OpenSourceLicenseCard(license: license)
                    }
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Open-Source-Lizenzen")
    }
}

/// One library: name, license name, project link and the verbatim license text.
private struct OpenSourceLicenseCard: View {
    let license: OpenSourceLicense

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text(license.name)
                .font(DesignTokens.Typography.label)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)

            Text(license.licenseName)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)

            Link(destination: license.projectURL) {
                HStack {
                    Text(license.projectURL.absoluteString.replacingOccurrences(of: "https://", with: ""))
                        .font(DesignTokens.Typography.caption)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(Text("Projektseite von \(license.name)"))

            Divider()

            Text(license.text)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: false)
    }
}

#Preview {
    NavigationStack {
        OpenSourceLicensesView()
    }
}
