import SwiftUI
import SwiftData
import AuthenticationServices

struct AccountSettingsView: View {
    private enum ManualSyncMessageStyle {
        case info
        case success
        case error
    }

    private static let manualSyncTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppContainerRuntime.self) private var appContainerRuntime
    @Query private var users: [User]
    @Query private var feeds: [RSSFeed]
    @Query private var folders: [Folder]
    @Environment(ICloudSyncMonitor.self) private var iCloudMonitor

    @State private var appleSignInError: String?
    @State private var isAppleSigningIn = false
    @State private var showRestartRequired = false

    @State private var showDeleteAllConfirm = false
    @State private var isDeletingData = false
    @State private var deletingStatus: LocalizedStringResource = "Daten werden gelöscht..."
    @State private var deleteResultMessage: LocalizedStringResource?
    @State private var deleteResultStyle: DataManagementMessageStyle = .success
    @State private var operationError: String?
    @State private var isManualSyncRunning = false
    @State private var manualSyncMessage: String?
    @State private var manualSyncMessageStyle: ManualSyncMessageStyle = .info
    @State private var manualSyncMessageToken = UUID()
    @State private var lastManualSyncAttemptAt: Date?
    @State private var offlineManager: OfflineManager?

    private var currentUser: User? { AccountManager.primaryUser(from: users) }
    private var isSignedInWithApple: Bool { currentUser?.appleUserID?.isEmpty == false }
    private var isICloudSyncEnabled: Bool {
        UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync)
    }
    private var isSyncPolicyRestartPending: Bool {
        UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
    }

    private var isICloudAvailable: Bool {
        if case .available = iCloudMonitor.syncStatus {
            return true
        }
        return false
    }

    private var accountIdentityLabel: String {
        isSignedInWithApple ? String(localized: "Mit Apple verknüpft") : String(localized: "Lokal")
    }

    private var syncStatusLabel: String {
        guard isSignedInWithApple else {
            return String(localized: "Sync aus (Apple-Link erforderlich)")
        }

        if isSyncPolicyRestartPending {
            return String(localized: "Sync wird nach Neustart aktiviert")
        }

        if isICloudSyncEnabled {
            return isICloudAvailable ? String(localized: "Sync aktiv") : String(localized: "Wartet auf iCloud")
        }

        return String(localized: "Sync wird nach Neustart aktiviert")
    }

    private var syncStatusIcon: String {
        guard isSignedInWithApple else { return "icloud.slash" }
        if isSyncPolicyRestartPending { return "arrow.clockwise" }
        if isICloudSyncEnabled {
            return isICloudAvailable ? "icloud.fill" : "icloud"
        }
        return "arrow.clockwise"
    }

    private var syncStatusColor: Color {
        guard isSignedInWithApple else { return .secondary }
        if isSyncPolicyRestartPending { return .secondary }
        if isICloudSyncEnabled {
            return isICloudAvailable ? .green : .orange
        }
        return .secondary
    }

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                        Text("Account-Status")
                            .font(DesignTokens.Typography.label)

                        HStack {
                            Label(accountIdentityLabel, systemImage: isSignedInWithApple ? "applelogo" : "person")
                                .font(DesignTokens.Typography.caption)
                            Spacer()
                            Label(syncStatusLabel, systemImage: syncStatusIcon)
                                .font(DesignTokens.Typography.caption)
                                .foregroundStyle(syncStatusColor)
                        }

                        if isSignedInWithApple {
                            Divider()
                                .padding(.vertical, DesignTokens.Spacing.xs)

                            Button {
                                Task { await runManualSync() }
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.sm) {
                                    if isManualSyncRunning {
                                        ProgressView()
                                            .scaleEffect(0.85)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath.icloud")
                                    }

                                    Text(isManualSyncRunning ? String(localized: "Synchronisierung wird gestartet…") : String(localized: "Jetzt synchronisieren"))
                                        .font(DesignTokens.Typography.caption)

                                    Spacer()
                                }
                                .padding(.vertical, DesignTokens.Spacing.sm)
                                .padding(.horizontal, DesignTokens.Spacing.sm)
                                .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm))
                            }
                            .buttonStyle(.plain)
                            .disabled(isManualSyncRunning)

                            if let lastManualSyncAttemptAt {
                                Text("Letzte manuelle Sync-Anfrage um \(Self.manualSyncTimeFormatter.string(from: lastManualSyncAttemptAt))")
                                    .font(DesignTokens.Typography.smallCaption)
                                    .foregroundStyle(.secondary)
                            }

                            if let manualSyncMessage {
                                HStack(spacing: DesignTokens.Spacing.xs) {
                                    Image(systemName: manualSyncMessageIcon)
                                    Text(manualSyncMessage)
                                }
                                .font(DesignTokens.Typography.smallCaption)
                                .foregroundStyle(manualSyncMessageColor)
                                .padding(.horizontal, DesignTokens.Spacing.sm)
                                .padding(.vertical, DesignTokens.Spacing.xs)
                                .background(
                                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm)
                                        .fill(manualSyncMessageColor.opacity(0.12))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm)
                                        .stroke(manualSyncMessageColor.opacity(0.25), lineWidth: 0.5)
                                )
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)

                    AppleSignInSection(
                        isSignedInWithApple: isSignedInWithApple,
                        appleSignInError: appleSignInError,
                        isAppleSigningIn: $isAppleSigningIn,
                        colorScheme: colorScheme,
                        onSignIn: { result in
                            handleAppleSignIn(result)
                            isAppleSigningIn = false
                        },
                        onSignOut: { signOutApple() }
                    )

                    ICloudSyncSection()

                    SpotlightToggleRow()
                        .padding(DesignTokens.Spacing.lg)
                        .glassCard(padding: false)

                    DataManagementSection(
                        isDeletingData: isDeletingData,
                        deletingStatus: deletingStatus,
                        deleteResultMessage: deleteResultMessage,
                        deleteResultStyle: deleteResultStyle,
                        operationError: operationError,
                        onDeleteAll: { showDeleteAllConfirm = true }
                    )
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Konto & iCloud")
        .animation(.easeInOut(duration: 0.2), value: manualSyncMessage != nil)
        .onAppear {
            if offlineManager == nil {
                offlineManager = OfflineManager(modelContext: modelContext)
            }
            let accountManager = AccountManager(modelContext: modelContext)
            _ = try? accountManager.enforceSingleUserInvariant()
            _ = try? accountManager.enforceAppleLinkedSyncPolicy()
            presentRestartIfRequired()
        }
        // OK must not clear `syncPolicyRestartRequired` — dismissing the
        // sheet is not a restart. WaveApp retires the flag after a
        // container is built that matches the stored policy.
        .alert("Bitte App neu starten", isPresented: $showRestartRequired) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Beende Wave bitte vollständig (Multitasking-Übersicht → nach oben wischen) und öffne sie erneut, damit die iCloud-Sync-Einstellung übernommen wird.")
        }
        .alert("Alle Daten zurücksetzen?", isPresented: $showDeleteAllConfirm) {
            Button("Abbrechen", role: .cancel) { }
            Button("Nur lokal zurücksetzen") {
                Task { await resetLocalDataOnly() }
            }
            Button("Alles inkl. iCloud löschen", role: .destructive) {
                Task { await deleteAllDataAndReset() }
            }
        } message: {
            Text("„Nur lokal zurücksetzen“ entfernt alle Daten auf diesem Gerät — inklusive Feeds und Ordner. Deine iCloud-Kopie bleibt erhalten und wird nach erneutem Apple-Login und Neustart wieder geladen.\n\n„Alles inkl. iCloud löschen“ entfernt zusätzlich die Feeds und Ordner in iCloud — diese Änderung wird auf alle deine Apple-Geräte mit Wave übertragen.")
        }
    }

    private var manualSyncMessageColor: Color {
        switch manualSyncMessageStyle {
        case .info:
            return .secondary
        case .success:
            return .green
        case .error:
            return .red
        }
    }

    private var manualSyncMessageIcon: String {
        switch manualSyncMessageStyle {
        case .info:
            return "info.circle"
        case .success:
            return "checkmark.circle.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        }
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                appleSignInError = "Unable to read Apple ID credential"
                return
            }

            let accountManager = AccountManager(modelContext: modelContext)
            do {
                _ = try accountManager.linkApple(
                    userID: credential.user,
                    email: credential.email,
                    fullName: credential.fullName
                )
                appleSignInError = nil
            } catch {
                appleSignInError = error.localizedDescription
                return
            }

            Task { @MainActor in
                let outcome = await ReturningUserLinkCoordinator.activateAndAdoptIfPossible(
                    appleUserID: credential.user,
                    modelContext: modelContext,
                    reloader: appContainerRuntime
                )
                if outcome == .deferredActivation {
                    presentRestartIfRequired()
                }
            }

        case .failure(let error):
            if (error as NSError).code != ASAuthorizationError.canceled.rawValue {
                appleSignInError = error.localizedDescription
            }
        }
    }

    private func signOutApple() {
        let accountManager = AccountManager(modelContext: modelContext)
        do {
            let outcome = try AppleUnlinkCoordinator.unlink(
                using: accountManager,
                runtime: appContainerRuntime
            )
            appleSignInError = nil
            if outcome == .restartRequired {
                presentRestartIfRequired()
            }
        } catch {
            appleSignInError = error.localizedDescription
        }
    }

    private func presentRestartIfRequired() {
        let requiresRestart = UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
        if requiresRestart {
            showRestartRequired = true
        }
    }

    /// Full local reset: deletes every on-device SwiftData record
    /// (feeds, folders, articles, progress, profiles, users) plus the
    /// offline cache. CloudKit is detached first so feed/folder deletes
    /// do not propagate — after Apple re-link, remote data can return.
    private func resetLocalDataOnly() async {
        isDeletingData = true
        deletingStatus = "Daten werden gelöscht..."
        deleteResultMessage = nil
        operationError = nil

        let defaults = UserDefaults.standard
        let runtime = appContainerRuntime

        do {
            let outcome = try DataResetManager.performLocalReset(
                defaults: defaults,
                runtime: runtime
            )

            if let offlineManager {
                try? offlineManager.clearAllCache()
            }
            BadgeManager.shared.clearBadge()
            defaults.synchronize()

            switch outcome {
            case .completedInSession:
                deleteResultStyle = .success
                deleteResultMessage = "Alle lokalen Daten wurden entfernt. Nach Apple-Login und Neustart holt Wave Feeds aus iCloud."
            case .deferredToNextLaunch:
                deleteResultStyle = .success
                deleteResultMessage = "Lokaler Reset vorbereitet. Bitte App neu starten — dann werden alle lokalen Daten entfernt."
            }
            showRestartRequired = true
        } catch {
            operationError = "Fehler: \(error.localizedDescription)"
        }

        isDeletingData = false
    }

    /// Full delete including CloudKit-synced feeds and folders. Waits for
    /// CloudKit to export the deletes before claiming the remote is empty.
    private func deleteAllDataAndReset() async {
        isDeletingData = true
        deletingStatus = "Wird an iCloud gesendet…"
        deleteResultMessage = nil
        operationError = nil

        do {
            let outcome = try await ICloudWipeCoordinator.wipe(
                context: modelContext,
                runtime: appContainerRuntime
            )

            if outcome != .refusedNotCloudKitBacked {
                if let offlineManager {
                    try? offlineManager.clearAllCache()
                }
                BadgeManager.shared.clearBadge()
            }

            switch outcome {
            case .exportedAndDetached:
                deleteResultStyle = .success
                deleteResultMessage = "Alle Daten wurden entfernt."
            case .exportedRestartRequired:
                deleteResultStyle = .success
                deleteResultMessage = "Alle Daten wurden entfernt."
                showRestartRequired = true
            case .exportStillPending:
                deleteResultStyle = .warning
                deleteResultMessage = "Lokale Daten sind entfernt. Die iCloud-Löschung läuft noch — bitte Wave geöffnet lassen."
            case .refusedNotCloudKitBacked:
                deleteResultStyle = .error
                deleteResultMessage = "iCloud-Löschen braucht einen aktiven Sync-Speicher. Bitte zuerst neu starten oder Apple verknüpfen."
            }
        } catch {
            operationError = "Fehler: \(error.localizedDescription)"
        }

        isDeletingData = false
    }

    @MainActor
    private func runManualSync() async {
        guard !isManualSyncRunning else { return }

        isManualSyncRunning = true
        lastManualSyncAttemptAt = Date()
        setManualSyncMessage(String(localized: "Synchronisierung wird gestartet…"), style: .info)

        let result = await ManualSyncRefreshManager().run(
            hasAppleLink: isSignedInWithApple,
            isICloudSyncEnabled: isICloudSyncEnabled,
            isRestartPending: isSyncPolicyRestartPending,
            refreshICloudStatus: { iCloudMonitor.refresh() },
            isICloudAvailable: { isICloudAvailable },
            currentCounts: { (feeds.count, folders.count) }
        )

        switch result {
        case .blockedNoAppleLink:
            setManualSyncMessage(String(localized: "Apple-Verknüpfung erforderlich."), style: .error)
        case .blockedRestartPending:
            clearManualSyncMessage()
            showRestartRequired = true
        case .blockedICloudUnavailable:
            setManualSyncMessage(String(localized: "iCloud ist aktuell nicht verfügbar."), style: .error)
        case .triggered:
            setManualSyncMessage(String(localized: "Synchronisierung wurde angestoßen."), style: .success, autoDismissAfter: 2.5)
        case .restoredFromCloud:
            setManualSyncMessage(String(localized: "Feeds und Ordner wurden synchronisiert."), style: .success, autoDismissAfter: 2.5)
        case .noRemoteDataYet:
            setManualSyncMessage(String(localized: "Keine Daten empfangen. Bitte später erneut versuchen."), style: .info)
        case .failed:
            setManualSyncMessage(String(localized: "Synchronisierung konnte nicht gestartet werden."), style: .error)
        }

        isManualSyncRunning = false
    }

    @MainActor
    private func setManualSyncMessage(
        _ text: String,
        style: ManualSyncMessageStyle,
        autoDismissAfter seconds: TimeInterval? = nil
    ) {
        manualSyncMessageStyle = style
        manualSyncMessage = text

        let token = UUID()
        manualSyncMessageToken = token

        guard let seconds else { return }
        Task {
            let nanoseconds = UInt64(max(0, seconds) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            await MainActor.run {
                guard manualSyncMessageToken == token else { return }
                clearManualSyncMessage()
            }
        }
    }

    @MainActor
    private func clearManualSyncMessage() {
        manualSyncMessage = nil
    }
}
