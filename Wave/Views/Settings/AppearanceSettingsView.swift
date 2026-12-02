import SwiftUI
import SwiftData

// MARK: - Badge Toggle Row

struct BadgeToggleRow: View {
    @Bindable private var preferences = CloudPreferencesManager.shared
    @Environment(\.modelContext) private var modelContext
    @State private var badgeEnableGeneration = 0
    @State private var badgeEnableTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Badge für Ungelesene anzeigen")
                        .font(DesignTokens.Typography.label)
                    Text(String(localized: "Zähler auf dem App-Symbol am Home-Bildschirm — nicht in der App-Liste"))
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: $preferences.showUnreadBadge)
                    .labelsHidden()
                    .accessibilityLabel(String(localized: "Badge für Ungelesene anzeigen"))
            }
        }
        .onChange(of: preferences.showUnreadBadge) { _, newValue in
            badgeEnableTask?.cancel()
            badgeEnableTask = nil
            badgeEnableGeneration += 1
            if !newValue {
                BadgeManager.shared.clearBadge()
                return
            }
            let generation = badgeEnableGeneration
            let unread = FeedLocalUnread.total(in: modelContext)
            badgeEnableTask = Task {
                let granted = await BadgeManager.shared.enableBadgesFromUserAction()
                switch BadgeEnableResolution.resolve(
                    isCancelled: Task.isCancelled,
                    requestedGeneration: generation,
                    currentGeneration: badgeEnableGeneration,
                    granted: granted
                ) {
                case .apply:
                    BadgeManager.shared.updateAppBadge(totalUnread: unread)
                case .snapOff:
                    preferences.showUnreadBadge = false
                case .ignore:
                    break
                }
            }
        }
    }
}

// MARK: - Unread Dots Toggle Row

// MARK: - Appearance Mode

enum AppearanceMode: String, CaseIterable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var label: String {
        switch self {
        case .system: return String(localized: "System")
        case .light: return String(localized: "Hell")
        case .dark: return String(localized: "Dunkel")
        }
    }

    var icon: String {
        switch self {
        case .system: return "iphone"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Appearance Settings View

struct AppearanceSettingsView: View {
    @Environment(\.wavePadSplitShell) private var padSplitShell
    @AppStorage(Constants.UserDefaultsKeys.appearanceMode) private var appearanceMode: String = AppearanceMode.system.rawValue

    private var selectedMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceMode) ?? .system
    }


    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                        Text("Wähle, ob Wave den System-Modus verwenden soll oder ob du einen eigenen Modus bevorzugst.")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: false)

                    VStack(spacing: 0) {
                        ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
                            Button {
                                withAnimation(DesignTokens.Animation.spring) {
                                    appearanceMode = mode.rawValue
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: mode.icon)
                                        .font(.system(size: 16))
                                        .foregroundStyle(mode == .dark ? .indigo : mode == .light ? .orange : .blue)
                                        .frame(width: 28)

                                    Text(mode.label)
                                        .font(DesignTokens.Typography.label)
                                        .foregroundStyle(.primary)

                                    Spacer()

                                    if selectedMode == mode {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(DesignTokens.Colors.accent)
                                    } else {
                                        Image(systemName: "circle")
                                            .font(.title3)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, DesignTokens.Spacing.lg)
                                .padding(.vertical, 14)
                            }

                            if mode != AppearanceMode.allCases.last {
                                Divider()
                                    .padding(.leading, 56)
                            }
                        }
                    }
                    .glassCard(padding: false)

                    AccentPresetPickerView()
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)

                    BadgeToggleRow()
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)

                    if padSplitShell {
                        IPadColumnLayoutPicker()
                            .padding(DesignTokens.Spacing.lg)
                            .glassCard(padding: false)
                    }

                    ThemePickerView()
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)

                    FontPickerView()
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle(String(localized: "Erscheinungsbild"))
    }
}

// MARK: - Accent Preset Picker

struct AccentPresetPickerView: View {
    @AppStorage(Constants.UserDefaultsKeys.appAccentPreset) private var accentPresetRaw: String = AppAccentPreset.default.rawValue

    private var accentPreset: AppAccentPreset {
        AppAccentPreset.resolved(storedRawValue: accentPresetRaw)
    }

    private let columns = [
        GridItem(.adaptive(minimum: 44, maximum: 56), spacing: 12)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "Akzentfarbe"))
                    .font(DesignTokens.Typography.label)
                Text(String(localized: "Gilt für Buttons und Hervorhebungen in der App — nicht für Lesethemen."))
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(AppAccentPreset.allCases) { preset in
                    AccentSwatchButton(
                        preset: preset,
                        isSelected: accentPreset == preset
                    ) {
                        withAnimation(DesignTokens.Animation.spring) {
                            accentPresetRaw = preset.rawValue
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(localized: "Akzentfarbe"))
        }
    }
}

private struct AccentSwatchButton: View {
    let preset: AppAccentPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(preset.swatchColor)
                    .frame(width: 44, height: 44)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(DesignTokens.Colors.onAccent)
                }
            }
            .overlay(
                Circle()
                    .strokeBorder(Color.primary.opacity(isSelected ? 0.35 : 0), lineWidth: 2)
                    .frame(width: 50, height: 50)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - Column Layout (F-009 / F-015 regular-width)

struct IPadColumnLayoutPicker: View {
    @AppStorage(Constants.UserDefaultsKeys.iPadColumnLayoutMode)
    private var columnLayoutMode: IPadColumnLayoutMode = .threeColumn

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack(alignment: .center, spacing: DesignTokens.Spacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Spaltenlayout"))
                        .font(DesignTokens.Typography.label)
                    Text(String(localized: "Wähle, ob Liste und Reader nebeneinander oder nacheinander erscheinen."))
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                }

                Spacer(minLength: 0)

                Picker(selection: $columnLayoutMode) {
                    ForEach(IPadColumnLayoutMode.allCases, id: \.self) { mode in
                        Text(mode.displayName)
                            .tag(mode)
                    }
                } label: {
                    Text(String(localized: "Spaltenlayout"))
                }
                .pickerStyle(.menu)
                .tint(DesignTokens.Colors.accent)
                .labelsHidden()
                .accessibilityLabel(String(localized: "Spaltenlayout"))
                .accessibilityValue(Text(columnLayoutMode.displayName))
            }
        }
    }
}
