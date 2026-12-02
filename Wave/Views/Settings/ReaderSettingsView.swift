import SwiftUI
import SwiftData
import UIKit

// MARK: - Spotlight Toggle Row

struct SpotlightToggleRow: View {
    @AppStorage(Constants.UserDefaultsKeys.spotlightSavedArticles) private var isEnabled = true

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Gespeicherte in der Systemsuche")
                    .font(DesignTokens.Typography.label)
                Text("Favoriten, Später Lesen und Downloads erscheinen in der Suche dieses Geräts. Sie bleiben auf dem Gerät.")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: $isEnabled)
                .labelsHidden()
                .accessibilityLabel(String(localized: "Gespeicherte in der Systemsuche"))
        }
        .onChange(of: isEnabled) { _, _ in
            ArticleSpotlightIndexer.requestSync()
        }
    }
}

// MARK: - Background Refresh Toggle Row

struct BackgroundRefreshToggleRow: View {
    @State private var refreshManager = BackgroundRefreshManager.shared

    private var backgroundRefreshAvailabilityHint: String? {
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available:
            return nil
        case .denied:
            return String(localized: "iOS Hintergrundaktualisierung ist deaktiviert (Einstellungen > Allgemein > Hintergrundaktualisierung).")
        case .restricted:
            return String(localized: "iOS Hintergrundaktualisierung ist auf diesem Gerät eingeschränkt.")
        @unknown default:
            return String(localized: "iOS Hintergrundaktualisierung ist derzeit nicht verfügbar.")
        }
    }

    private var lastRunStatusText: String? {
        guard let result = refreshManager.lastRunResult else { return nil }
        switch result {
        case .success(let refreshedFeeds):
            return String(localized: "\(refreshedFeeds) Feeds erfolgreich aktualisiert")
        case .partialSuccess(let refreshedFeeds, let failedFeeds):
            return String(localized: "Teilweise erfolgreich: \(refreshedFeeds) ok, \(failedFeeds) fehlgeschlagen")
        case .failed:
            return String(localized: "Letzte Ausführung fehlgeschlagen")
        case .skippedNoFeeds:
            return String(localized: "Keine Feeds vorhanden")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hintergrundaktualisierung")
                        .font(DesignTokens.Typography.label)
                    Text("Feeds automatisch im Hintergrund aktualisieren")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: $refreshManager.isBackgroundRefreshEnabled)
                    .labelsHidden()
            }

            if let lastAttempt = refreshManager.lastRefreshAttemptDate {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.caption2)
                    Text("Letzte Ausführung: \(lastAttempt, style: .relative)")
                        .font(DesignTokens.Typography.smallCaption)
                }
                .foregroundStyle(.secondary)
            }

            if let lastRefresh = refreshManager.lastRefreshDate {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle")
                        .font(.caption2)
                    Text("Letzter Erfolg: \(lastRefresh, style: .relative)")
                        .font(DesignTokens.Typography.smallCaption)
                }
                .foregroundStyle(.secondary)
            }

            if let lastRunStatusText {
                Text(lastRunStatusText)
                    .font(DesignTokens.Typography.smallCaption)
                    .foregroundStyle(.secondary)
            }

            if let backgroundRefreshAvailabilityHint {
                Text(backgroundRefreshAvailabilityHint)
                    .font(DesignTokens.Typography.smallCaption)
                    .foregroundStyle(.orange)
            }
        }
        .onChange(of: refreshManager.isBackgroundRefreshEnabled) { _, newValue in
            if newValue {
                BackgroundRefreshManager.shared.scheduleNextRefresh()
            } else {
                BackgroundRefreshManager.shared.cancelAllRefreshTasks()
            }
        }
    }
}

// MARK: - Reader Preferences Row

struct ReaderPreferencesRow: View {
    @AppStorage("readerPreset") private var readerPreset: ReaderPreset = .normal
    @AppStorage("readerFontSize") private var fontSize: Double = 17
    @AppStorage("readerLineSpacing") private var lineSpacing: Double = 10
    @AppStorage("readerDensity") private var readerDensity: ReaderDensity = .comfortable
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Leseerlebnis")
                    .font(DesignTokens.Typography.label)
                Text("Wähle eine Vorlage oder passe mit Schiebereglern an")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
            }

            // All controls share one flat rhythm inside the outer glassCard —
            // nested per-row glass boxes made Font size / Density look orphaned (B-006).
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                    Text("Textgrößen-Vorlage")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)

                    Picker("Preset", selection: $readerPreset) {
                        ForEach(ReaderPreset.allCases, id: \.self) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: readerPreset) { _, newPreset in
                        withAnimation(.easeInOut(duration: 0.2)) {
                            fontSize = newPreset.baseSize
                            lineSpacing = newPreset.lineSpacing
                        }
                    }

                    Text(readerPreset.description)
                        .font(DesignTokens.Typography.smallCaption)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                }

                readerSliderRow(
                    label: "Schriftgröße",
                    value: $fontSize,
                    range: 14...22,
                    step: 1
                )

                readerSliderRow(
                    label: "Zeilenabstand",
                    value: $lineSpacing,
                    range: 4...16,
                    step: 2
                )

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                    Text("Lesedichte")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)

                    Picker("Lesedichte", selection: $readerDensity) {
                        ForEach(ReaderDensity.allCases, id: \.self) { density in
                            Text(density.displayName).tag(density)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            Text("Der schnelle braune Fuchs springt über den faulen Hund. So werden deine Artikel mit den gewählten Einstellungen aussehen.")
                .font(.system(size: fontSize))
                .lineSpacing(fontSize * (readerDensity.lineHeight - 1))
                .foregroundStyle(DesignTokens.Colors.textSecondary)
                .padding(DesignTokens.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm)
                        .stroke(DesignTokens.Colors.accent.opacity(0.3), lineWidth: 0.5)
                )
        }
    }

    @ViewBuilder
    private func readerSliderRow(
        label: LocalizedStringKey,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        let valueText = "\(Int(value.wrappedValue))"
        let slider = Slider(value: value, in: range, step: step)
            .tint(DesignTokens.Colors.accent)
            .accessibilityLabel(label)
            .accessibilityValue(Text(verbatim: valueText))

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack {
                    Text(label)
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                        .accessibilityHidden(true)
                    Spacer(minLength: 8)
                    Text(verbatim: valueText)
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(DesignTokens.Colors.accent)
                        .monospacedDigit()
                        .accessibilityHidden(true)
                }
                slider
            }
        } else {
            HStack(spacing: DesignTokens.Spacing.sm) {
                Text(label)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
                    .frame(minWidth: 110, alignment: .leading)
                    .layoutPriority(1)
                    .accessibilityHidden(true)

                slider

                Text(verbatim: valueText)
                    .font(DesignTokens.Typography.caption)
                    .frame(minWidth: 30, alignment: .trailing)
                    .foregroundStyle(DesignTokens.Colors.accent)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Reader Settings View

struct ReaderSettingsView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Environment(\.modelContext) private var modelContext
    @Query private var feeds: [RSSFeed]
    @State private var isAutoExtractExpanded = false

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    ReaderPreferencesRow()
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)

                    // Auto ReaderView section
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        Text("Auto ReaderView")
                            .font(DesignTokens.Typography.label)

                        Text("Artikel automatisch in der optimierten Leseansicht öffnen")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)

                        StatRow(
                            label: "Aktivierte Feeds",
                            value: "\(feeds.filter { $0.autoExtractFullContent }.count) / \(feeds.count)"
                        )

                        Divider()

                        HStack(spacing: DesignTokens.Spacing.md) {
                            GlassButton(
                                String(localized: "Alle aktivieren"),
                                icon: "bolt.fill",
                                style: feeds.isEmpty ? .disabled : .primary
                            ) {
                                for feed in feeds {
                                    feed.autoExtractFullContent = true
                                }
                                modelContext.save(.userAction, "auto extract all", center: saveFailures)
                            }

                            GlassButton(
                                String(localized: "Alle deaktivieren"),
                                icon: "bolt.slash.fill",
                                style: feeds.isEmpty ? .disabled : .secondary
                            ) {
                                for feed in feeds {
                                    feed.autoExtractFullContent = false
                                }
                                modelContext.save(.userAction, "auto extract none", center: saveFailures)
                            }
                        }

                        if !feeds.isEmpty {
                            Divider()

                            Button {
                                withAnimation(DesignTokens.LiquidGlass.controlStateAnimation) {
                                    isAutoExtractExpanded.toggle()
                                }
                            } label: {
                                HStack {
                                    Text(isAutoExtractExpanded ? "Einzelne Feeds ausblenden" : "Einzelne Feeds konfigurieren")
                                        .font(DesignTokens.Typography.caption)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.medium))
                                        .rotationEffect(.degrees(isAutoExtractExpanded ? 90 : 0))
                                }
                                .foregroundStyle(DesignTokens.Colors.accent)
                            }

                            if isAutoExtractExpanded {
                                ForEach(feeds.sorted(by: { $0.title < $1.title })) { feed in
                                    HStack {
                                        FeedFaviconView(feed: feed, size: 20, cornerRadius: 4)

                                        Text(feed.title)
                                            .font(DesignTokens.Typography.caption)
                                            .lineLimit(1)

                                        Spacer()

                                        Toggle("", isOn: Binding(
                                            get: { feed.autoExtractFullContent },
                                            set: { newValue in
                                                feed.autoExtractFullContent = newValue
                                                modelContext.save(.userAction, "auto extract toggle", center: saveFailures)
                                            }
                                        ))
                                        .labelsHidden()
                                    }
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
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
        .navigationTitle("Reader")
    }
}
