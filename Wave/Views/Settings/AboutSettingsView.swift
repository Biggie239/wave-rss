import SwiftUI

struct AboutSettingsView: View {
    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        HStack {
                            Text("App-Version")
                                .font(DesignTokens.Typography.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1")
                                .font(DesignTokens.Typography.label)
                        }

                        Divider()

                        HStack {
                            Text("Entwickler")
                                .font(DesignTokens.Typography.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("buildingvibes.de")
                                .font(DesignTokens.Typography.label)
                        }

                        Divider()

                        HStack {
                            Text("Design")
                                .font(DesignTokens.Typography.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("Liquid Vibes by @BuildingVibes")
                                .font(DesignTokens.Typography.caption)
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)

                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        Text("Wave Reader — Ein moderner RSS-Feed-Reader mit wunderschönem Liquid Vibes Design. Lokal-orientiert, privat und synchronisiert über iCloud.")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)

                        Divider()

                        Link(destination: URL(string: "https://buildingvibes.de")!) {
                            HStack {
                                Image(systemName: "globe")
                                    .foregroundStyle(DesignTokens.Colors.accent)
                                Text("buildingvibes.de")
                                    .font(DesignTokens.Typography.caption)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Divider()

                        NavigationLink {
                            PrivacyPolicyView()
                        } label: {
                            HStack {
                                Image(systemName: "hand.raised")
                                    .foregroundStyle(DesignTokens.Colors.accent)
                                Text("Datenschutz")
                                    .font(DesignTokens.Typography.caption)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Divider()

                        NavigationLink {
                            OpenSourceLicensesView()
                        } label: {
                            HStack {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(DesignTokens.Colors.accent)
                                    .accessibilityHidden(true)
                                Text("Open-Source-Lizenzen")
                                    .font(DesignTokens.Typography.caption)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }

                        Divider()

                        NavigationLink {
                            SupportFAQView()
                        } label: {
                            HStack {
                                Image(systemName: "questionmark.circle")
                                    .foregroundStyle(DesignTokens.Colors.accent)
                                Text("Hilfe & FAQ")
                                    .font(DesignTokens.Typography.caption)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Divider()

                        Link(destination: ReviewPromptCoordinator.writeReviewURL) {
                            HStack {
                                Image(systemName: "star")
                                    .foregroundStyle(DesignTokens.Colors.accent)
                                Text("Wave bewerten")
                                    .font(DesignTokens.Typography.caption)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Über")
    }
}
