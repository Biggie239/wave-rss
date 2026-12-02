import SwiftUI
import SwiftData

/// Sheet presented when an external source (deep link, "Open with…",
/// share-sheet hand-off) has nominated a feed for import. Lets the
/// user confirm and optionally pick a destination folder before the
/// subscription is committed via `FeedManager.addFeed(url:)`.
struct FeedImportConfirmView: View {
    let pending: PendingFeedImport
    let onDismiss: (Bool) -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @State private var selectedFolder: Folder?
    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var feedManager: FeedManager?

    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.lg) {
                heroIcon

                VStack(spacing: DesignTokens.Spacing.sm) {
                    Text(String(localized: "Feed abonnieren?"))
                        .font(.title2.weight(.semibold))
                    Text(pending.displayURL)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .truncationMode(.middle)
                        .padding(.horizontal, DesignTokens.Spacing.md)
                        .multilineTextAlignment(.center)
                }

                if !folders.isEmpty {
                    folderPicker
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                Spacer()

                actionButtons
            }
            .padding(DesignTokens.Spacing.lg)
            .navigationTitle(String(localized: "Import"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Abbrechen")) { onDismiss(false) }
                }
            }
            .onAppear {
                if feedManager == nil {
                    feedManager = FeedManager(modelContext: modelContext)
                }
            }
        }
    }

    // MARK: - Pieces

    private var heroIcon: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(0.15))
                .frame(width: 80, height: 80)
            Image(systemName: "dot.radiowaves.up.forward")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(Color.accentColor)
        }
        .padding(.top, DesignTokens.Spacing.lg)
    }

    private var folderPicker: some View {
        Picker(selection: $selectedFolder) {
            Text(String(localized: "Kein Ordner")).tag(Optional<Folder>.none)
            ForEach(folders, id: \.id) { folder in
                Text(folder.name).tag(Optional(folder))
            }
        } label: {
            Text(String(localized: "Ordner"))
        }
        .pickerStyle(.menu)
        .padding(.horizontal, DesignTokens.Spacing.md)
        .padding(.vertical, DesignTokens.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.systemBackground).opacity(0.5))
        )
    }

    private var actionButtons: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            GlassButton(
                String(localized: "Abonnieren"),
                icon: "checkmark.circle.fill",
                style: .primary
            ) {
                Task { await runImport() }
            }
            .disabled(isImporting)
            .opacity(isImporting ? 0.5 : 1)
        }
    }

    // MARK: - Import action

    private func runImport() async {
        guard let feedManager else { return }
        isImporting = true
        errorMessage = nil

        do {
            let url = try resolveImportURL()
            _ = try await feedManager.addFeed(url: url, folder: selectedFolder)
            onDismiss(true)
        } catch {
            errorMessage = FeedError.classify(error).errorDescription
                ?? error.localizedDescription
            isImporting = false
        }
    }

    private func resolveImportURL() throws -> URL {
        switch pending.source {
        case .remoteURL(let url):
            return url
        case .localFile:
            // v1 scope: surface a clear error for local files. Layer 3
            // (Share Extension) and a follow-up file-content parse
            // pass will own this path properly.
            throw NSError(
                domain: "WaveFeedImport",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: String(
                    localized: "Lokale Feed-Dateien werden in einer kommenden Version unterstützt — bitte den Feed direkt per URL hinzufügen."
                )]
            )
        }
    }
}
