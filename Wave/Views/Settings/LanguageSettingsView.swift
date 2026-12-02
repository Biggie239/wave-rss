import SwiftUI

// MARK: - App Language

enum AppLanguage: String, CaseIterable {
    case system = "system"
    case german = "de"
    case english = "en"
    case spanish = "es"
    case french = "fr"

    var label: String {
        switch self {
        case .system: return String(localized: "System")
        case .german: return "Deutsch"
        case .english: return "English"
        case .spanish: return "Español"
        case .french: return "Français"
        }
    }

    var flag: String {
        switch self {
        case .system: return "🌐"
        case .german: return "🇩🇪"
        case .english: return "🇬🇧"
        case .spanish: return "🇪🇸"
        case .french: return "🇫🇷"
        }
    }
}

// MARK: - Language Settings View

struct LanguageSettingsView: View {
    @AppStorage(Constants.UserDefaultsKeys.preferredLanguage) private var preferredLanguage: String = AppLanguage.system.rawValue
    @State private var showRestartAlert = false
    @State private var pendingLanguage: AppLanguage?

    private var selectedLanguage: AppLanguage {
        AppLanguage(rawValue: preferredLanguage) ?? .system
    }

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                        Text("Wähle die Sprache für die App. \"System\" verwendet die Gerätesprache.")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: false)

                    VStack(spacing: 0) {
                        ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                            Button {
                                selectLanguage(language)
                            } label: {
                                HStack(spacing: 12) {
                                    Text(language.flag)
                                        .font(.system(size: 22))
                                        .frame(width: 28)

                                    Text(language.label)
                                        .font(DesignTokens.Typography.label)
                                        .foregroundStyle(.primary)

                                    Spacer()

                                    if selectedLanguage == language {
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

                            if language != AppLanguage.allCases.last {
                                Divider()
                                    .padding(.leading, 56)
                            }
                        }
                    }
                    .glassCard(padding: false)
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle(String(localized: "Sprache"))
        .alert(String(localized: "Sprache ändern?"), isPresented: $showRestartAlert) {
            Button(String(localized: "Abbrechen"), role: .cancel) {
                pendingLanguage = nil
            }
            Button(String(localized: "Übernehmen")) {
                applyLanguagePreference()
            }
        } message: {
            Text("Beende Wave nach dem Bestätigen vollständig (Multitasking-Übersicht → nach oben wischen) und öffne sie erneut, damit die neue Sprache übernommen wird.")
        }
    }

    private func selectLanguage(_ language: AppLanguage) {
        guard language != selectedLanguage else { return }
        pendingLanguage = language
        showRestartAlert = true
    }

    /// Persists the user's language preference. The `AppleLanguages`
    /// override only takes effect after the next cold start —
    /// previously we forced this with `exit(0)`, but Apple's
    /// guidelines treat programmatic termination as Review-risky and
    /// poor UX. The alert above instructs the user to relaunch
    /// manually, the runtime stays well-behaved.
    private func applyLanguagePreference() {
        guard let language = pendingLanguage else { return }

        withAnimation(DesignTokens.Animation.spring) {
            preferredLanguage = language.rawValue
        }

        switch language {
        case .system:
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        case .german:
            UserDefaults.standard.set(["de"], forKey: "AppleLanguages")
        case .english:
            UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        case .spanish:
            UserDefaults.standard.set(["es"], forKey: "AppleLanguages")
        case .french:
            UserDefaults.standard.set(["fr"], forKey: "AppleLanguages")
        }
        UserDefaults.standard.synchronize()

        pendingLanguage = nil
    }
}
