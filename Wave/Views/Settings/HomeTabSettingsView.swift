import SwiftUI
import SwiftData
import UIKit

struct HomeTabSettingsView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Environment(\.modelContext) private var modelContext
    @Query private var feeds: [RSSFeed]
    @Query private var feedLocalStates: [FeedLocalState]
    @State private var isFeedListExpanded = true

    private var enabledFeedsCount: Int {
        feeds.filter { $0.showInHome }.count
    }

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    BackgroundRefreshToggleRow()
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)

                    // Info section
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        HStack(spacing: DesignTokens.Spacing.md) {
                            Image(systemName: "house.fill")
                                .font(.title2)
                                .foregroundStyle(.orange)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Start-Tab Feeds")
                                    .font(DesignTokens.Typography.label)
                                Text("Wähle welche Feeds im Start-Tab erscheinen")
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()
                        }

                        StatRow(
                            label: "Feeds im Start-Tab",
                            value: "\(enabledFeedsCount) / \(feeds.count)"
                        )
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)

                    // Bulk actions
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        Text("Schnellaktionen")
                            .font(DesignTokens.Typography.label)

                        HStack(spacing: DesignTokens.Spacing.md) {
                            GlassButton(
                                String(localized: "Alle anzeigen"),
                                icon: "checkmark.circle.fill",
                                style: feeds.isEmpty ? .disabled : .primary
                            ) {
                                for feed in feeds {
                                    feed.showInHome = true
                                }
                                modelContext.save(.userAction, "show all in home", center: saveFailures)
                            }

                            GlassButton(
                                String(localized: "Alle ausblenden"),
                                icon: "eye.slash",
                                style: feeds.isEmpty ? .disabled : .secondary
                            ) {
                                for feed in feeds {
                                    feed.showInHome = false
                                }
                                modelContext.save(.userAction, "hide all from home", center: saveFailures)
                            }
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)

                    // Feed list
                    if !feeds.isEmpty {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            Button {
                                withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                                    isFeedListExpanded.toggle()
                                }
                            } label: {
                                HStack {
                                    Text("Feeds")
                                        .font(DesignTokens.Typography.label)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.medium))
                                        .rotationEffect(.degrees(isFeedListExpanded ? 90 : 0))
                                }
                                .foregroundStyle(.primary)
                            }

                            if isFeedListExpanded {
                                VStack(spacing: 0) {
                                    ForEach(feeds.sorted(by: { $0.title < $1.title })) { feed in
                                        VStack(spacing: 0) {
                                            HStack(spacing: DesignTokens.Spacing.sm) {
                                                FeedFaviconView(feed: feed, size: 24, cornerRadius: 4)

                                                // Feed title
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(feed.title)
                                                        .font(DesignTokens.Typography.caption)
                                                        .lineLimit(1)

                                                    if (FeedLocalUnread.countsByFeedID(feedLocalStates)[feed.id] ?? 0) > 0 {
                                                        Text("\(FeedLocalUnread.countsByFeedID(feedLocalStates)[feed.id] ?? 0) ungelesen")
                                                            .font(DesignTokens.Typography.smallCaption)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }

                                                Spacer()

                                                // Toggle
                                                Toggle("", isOn: Binding(
                                                    get: { feed.showInHome },
                                                    set: { newValue in
                                                        feed.showInHome = newValue
                                                        modelContext.save(.userAction, "show in home toggle", center: saveFailures)
                                                    }
                                                ))
                                                .labelsHidden()
                                                .tint(.orange)
                                            }
                                            .padding(.vertical, DesignTokens.Spacing.sm)

                                            if feed != feeds.sorted(by: { $0.title < $1.title }).last {
                                                Divider()
                                            }
                                        }
                                    }
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)
                    } else {
                        VStack(spacing: DesignTokens.Spacing.md) {
                            Image(systemName: "newspaper")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)
                            Text("Noch keine Feeds")
                                .font(DesignTokens.Typography.label)
                            Text("Füge Feeds hinzu, um deinen Start-Tab anzupassen")
                                .font(DesignTokens.Typography.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(DesignTokens.Spacing.xl)
                        .glassCard(padding: false)
                    }

                    // Info note
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Image(systemName: "info.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Text("Ausgeblendete Feeds erscheinen weiterhin im Feeds-Tab. Nur der Start-Tab ist betroffen.")
                            .font(DesignTokens.Typography.smallCaption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(DesignTokens.Spacing.md)
                    .glassCard(padding: false)
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Start-Tab")
    }
}
