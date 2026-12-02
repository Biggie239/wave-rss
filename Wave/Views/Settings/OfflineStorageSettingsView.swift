import SwiftUI
import SwiftData

struct OfflineStorageSettingsView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var offlineManager: OfflineManager?
    @State private var cacheSize: String = "Calculating..."
    @State private var downloadedCount: Int = 0
    @State private var isClearing = false

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        StatRow(label: "Heruntergeladene Artikel", value: "\(downloadedCount)")
                        StatRow(label: "Cache-Größe", value: cacheSize)

                        Divider()

                        Button {
                            Task {
                                await clearCache()
                            }
                        } label: {
                            HStack {
                                Spacer()
                                if isClearing {
                                    ProgressView()
                                        .progressViewStyle(.circular)
                                        .tint(.red)
                                } else {
                                    Image(systemName: "trash")
                                    Text("Alle Downloads löschen")
                                }
                                Spacer()
                            }
                            .font(DesignTokens.Typography.label)
                            .foregroundStyle(.red)
                            .padding(.vertical, DesignTokens.Spacing.sm)
                        }
                        .disabled(isClearing || downloadedCount == 0)
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Offline-Speicher")
        .onAppear {
            if offlineManager == nil {
                offlineManager = OfflineManager(modelContext: modelContext)
            }
            updateStorageStats()
        }
    }

    private func updateStorageStats() {
        guard let offlineManager else { return }
        cacheSize = offlineManager.formatCacheSize()
        downloadedCount = offlineManager.getDownloadedCount()
    }

    private func clearCache() async {
        guard let offlineManager else { return }

        isClearing = true

        do {
            try offlineManager.clearAllCache()
            updateStorageStats()
        } catch {
            // Silently fail
        }

        isClearing = false
    }
}
