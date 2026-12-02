import SwiftUI

// MARK: - Settings Section Enum

enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case profile
    case homeTab
    case appearance
    case language
    case reader
    case readingInsights
    case importExport
    case account
    case offlineStorage
    case about

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .profile: return String(localized: "Profil")
        case .homeTab: return String(localized: "Start-Tab")
        case .appearance: return String(localized: "Erscheinungsbild")
        case .language: return String(localized: "Sprache")
        case .reader: return String(localized: "Reader")
        case .readingInsights: return String(localized: "Leseaktivität")
        case .importExport: return String(localized: "Import / Export")
        case .account: return String(localized: "Konto & iCloud")
        case .offlineStorage: return String(localized: "Offline-Speicher")
        case .about: return String(localized: "Über")
        }
    }

    var icon: String {
        switch self {
        case .profile: return "person.circle.fill"
        case .homeTab: return "house.fill"
        case .appearance: return "circle.lefthalf.filled"
        case .language: return "globe"
        case .reader: return "textformat.size"
        case .readingInsights: return "chart.bar.fill"
        case .importExport: return "square.and.arrow.up.on.square"
        case .account: return "icloud"
        case .offlineStorage: return "arrow.down.circle"
        case .about: return "info.circle"
        }
    }

    var iconColor: Color {
        switch self {
        case .profile: return .blue
        case .homeTab: return .orange
        case .appearance: return .purple
        case .language: return .teal
        case .reader: return .green
        case .readingInsights: return .orange
        case .importExport: return .indigo
        case .account: return .cyan
        case .offlineStorage: return .mint
        case .about: return .gray
        }
    }
}

// MARK: - Settings Section Destination

/// Shared destination for a settings section — used by stack push (iPhone /
/// two-column) and by the iPad three-column detail pane (B-021).
struct SettingsSectionDestination: View {
    let section: SettingsSection

    var body: some View {
        switch section {
        case .profile:
            ProfileView()
        case .homeTab:
            HomeTabSettingsView()
        case .appearance:
            AppearanceSettingsView()
        case .language:
            LanguageSettingsView()
        case .reader:
            ReaderSettingsView()
        case .readingInsights:
            ReadingInsightsView()
        case .importExport:
            ImportExportSettingsView()
        case .account:
            AccountSettingsView()
        case .offlineStorage:
            OfflineStorageSettingsView()
        case .about:
            AboutSettingsView()
        }
    }
}

struct SettingsDetailPlaceholderView: View {
    var body: some View {
        EmptyStateView(
            icon: "gearshape",
            title: String(localized: "Einstellung wählen"),
            subtitle: String(localized: "Wähle links eine Einstellung, um sie hier anzuzeigen.")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WaveBackground())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Settings list presentation

/// Stack push (iPhone / two-column) vs. selection that fills the detail column.
enum SettingsListMode {
    case stackPush
    case columnSelection(Binding<SettingsSection?>)
}

// MARK: - Settings View

struct SettingsView: View {
    @Environment(ICloudSyncMonitor.self) private var iCloudMonitor
    @ScaledMetric(relativeTo: .callout) private var rowIconWidth: CGFloat = 24

    var listMode: SettingsListMode = .stackPush

    var body: some View {
        ZStack {
            WaveBackground()

            switch listMode {
            case .stackPush:
                stackPushList
            case .columnSelection(let selection):
                columnSelectionList(selection: selection)
            }
        }
        .navigationTitle(String(localized: "Einstellungen"))
        .onAppear {
            iCloudMonitor.refresh()
        }
    }

    private var stackPushList: some View {
        List {
            ForEach(SettingsSection.allCases) { section in
                NavigationLink(value: section) {
                    settingsRowLabel(for: section)
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationDestination(for: SettingsSection.self) { section in
            SettingsSectionDestination(section: section)
        }
    }

    private func columnSelectionList(selection: Binding<SettingsSection?>) -> some View {
        List {
            ForEach(SettingsSection.allCases) { section in
                Button {
                    selection.wrappedValue = section
                } label: {
                    settingsRowLabel(for: section)
                }
                .buttonStyle(SettingsRowButtonStyle())
                .listRowBackground(Color.clear)
                .accessibilityAddTraits(selection.wrappedValue == section ? .isSelected : [])
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func settingsRowLabel(for section: SettingsSection) -> some View {
        HStack(spacing: 12) {
            Image(systemName: section.icon)
                .font(.callout)
                .foregroundStyle(section.iconColor)
                .frame(width: rowIconWidth)

            Text(section.displayName)
                .font(.subheadline)
                .foregroundStyle(.primary)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// List rows only hit-test the label. This style stretches that label across the row.
private struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}
