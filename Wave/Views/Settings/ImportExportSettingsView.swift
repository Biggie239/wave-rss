import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct OPMLExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.opml, .xml] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ImportExportSettingsView: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    @Environment(\.modelContext) private var modelContext
    @Query private var feeds: [RSSFeed]
    @Query private var folders: [Folder]

    private var importManager = OPMLImportManager.shared

    @State private var showFilePicker = false
    @State private var showExportFileExporter = false
    @State private var exportDocument: OPMLExportDocument?
    @State private var exportFilename = ""
    @State private var temporaryExportURL: URL?
    @State private var exportResultMessage: String?
    @State private var showErrorLogShare = false

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.md) {
                    // Import section
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        HStack(spacing: DesignTokens.Spacing.md) {
                            Image(systemName: "square.and.arrow.down.on.square")
                                .font(.title2)
                                .foregroundStyle(DesignTokens.Colors.accent)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Feeds importieren")
                                    .font(.subheadline.weight(.medium))
                                Text("Importiere deine Feeds aus einer OPML-Datei")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()
                        }

                        if importManager.isProcessing {
                            HStack(spacing: DesignTokens.Spacing.sm) {
                                ProgressView()
                                    .progressViewStyle(.circular)
                                    .tint(.white)
                                Text("Importiere...")
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DesignTokens.Spacing.md)
                            .background(waveAccentFill)
                            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md))
                        } else {
                            GlassButton(
                                String(localized: "OPML-Datei wählen"),
                                icon: "doc.badge.plus",
                                style: .primary
                            ) {
                                showFilePicker = true
                            }
                        }

                        if importManager.isProcessing && importManager.importTotal > 0 {
                            VStack(spacing: 6) {
                                ProgressView(value: Double(importManager.importProgress), total: Double(importManager.importTotal))
                                    .tint(DesignTokens.Colors.accent)
                                Text("Importiere \(importManager.importProgress) von \(importManager.importTotal) Feeds...")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let importResult = importManager.importResult {
                            let outcome = importManager.importOutcome ?? .success

                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                                Text(importResult)
                                    .font(.caption)
                                    .foregroundStyle(outcome == .failure ? .red : outcome == .warning ? .orange : .green)
                                    .fontWeight(outcome == .failure ? .semibold : .regular)

                                // Error log download button
                                if let logURL = importManager.errorLogFileURL {
                                    Button {
                                        showErrorLogShare = true
                                    } label: {
                                        HStack(spacing: DesignTokens.Spacing.xs) {
                                            Image(systemName: "square.and.arrow.down")
                                            Text("Fehler-Log herunterladen")
                                        }
                                        .font(.caption)
                                        .foregroundStyle(DesignTokens.Colors.accent)
                                    }
                                    .sheet(isPresented: $showErrorLogShare) {
                                        ShareSheet(items: [logURL])
                                            .waveSheetPresentationStyle()
                                    }
                                }
                            }
                            .padding(DesignTokens.Spacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm))
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)

                    // Export section
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        HStack(spacing: DesignTokens.Spacing.md) {
                            Image(systemName: "square.and.arrow.up.on.square")
                                .font(.title2)
                                .foregroundStyle(.green)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Feeds exportieren")
                                    .font(.subheadline.weight(.medium))
                                Text("Exportiere deine Feeds als OPML-Datei")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()
                        }

                        GlassButton(
                            String(localized: "Feeds exportieren (\(feeds.count))"),
                            icon: "square.and.arrow.up",
                            style: feeds.isEmpty ? .disabled : .primary
                        ) {
                            exportFeeds()
                        }

                        if let exportResultMessage {
                            Text(exportResultMessage)
                                .font(.caption)
                                .foregroundStyle(exportResultMessage.hasPrefix("Fehler") ? .red : .green)
                                .padding(DesignTokens.Spacing.sm)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm))
                        }
                    }
                    .padding(DesignTokens.Spacing.lg)
                    .glassCard(padding: false)

                    // About OPML
                    HStack(alignment: .top, spacing: DesignTokens.Spacing.sm) {
                        Image(systemName: "info.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Text("Standardformat für RSS-Reader • Bewahrt Ordner • Einfacher Gerätewechsel")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(DesignTokens.Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: false)
                }
                .padding(DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxxxl * 2)
            }
        }
        .navigationTitle("Import / Export")
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [.xml, .opml],
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result: result)
        }
        .fileExporter(
            isPresented: $showExportFileExporter,
            document: exportDocument,
            contentType: .opml,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success:
                exportResultMessage = String(localized: "Export erfolgreich")
            case .failure(let error):
                let nsError = error as NSError
                if nsError.domain == NSCocoaErrorDomain, nsError.code == NSUserCancelledError {
                    exportResultMessage = nil
                } else {
                    exportResultMessage = "Fehler: \(error.localizedDescription)"
                }
            }
            cleanupTemporaryExportFile()
        }
    }

    private func handleFileImport(result: Result<[URL], Error>) {
        importManager.isProcessing = true
        importManager.importResult = nil
        importManager.importOutcome = nil
        importManager.errorLogFileURL = nil

        switch result {
        case .success(let urls):
            guard let url = urls.first else {
                importManager.importResult = String(localized: "Fehler: Keine Datei ausgewählt")
                importManager.importOutcome = .failure
                importManager.isProcessing = false
                return
            }

            Task {
                await importOPML(from: url)
            }

        case .failure(let error):
            importManager.importResult = "Fehler: \(error.localizedDescription)"
            importManager.importOutcome = .failure
            importManager.isProcessing = false
        }
    }

    private func exportFeeds() {
        guard !feeds.isEmpty else {
            return
        }

        let exporter = OPMLExporter()
        let opmlString = exporter.generateOPML(feeds: feeds, folders: folders)

        guard let fileURL = exporter.exportToFile(opml: opmlString) else {
            exportResultMessage = String(localized: "Fehler: Export fehlgeschlagen")
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            exportDocument = OPMLExportDocument(data: data)
            exportFilename = fileURL.deletingPathExtension().lastPathComponent
            temporaryExportURL = fileURL
            exportResultMessage = nil
            showExportFileExporter = true
        } catch {
            exportResultMessage = "Fehler: \(error.localizedDescription)"
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func cleanupTemporaryExportFile() {
        guard let temporaryExportURL else {
            return
        }
        try? FileManager.default.removeItem(at: temporaryExportURL)
        self.temporaryExportURL = nil
    }

    private func importOPML(from url: URL) async {
        guard url.startAccessingSecurityScopedResource() else {
            await MainActor.run {
                importManager.importResult = String(localized: "Fehler: Zugriff auf Datei nicht möglich")
                importManager.importOutcome = .failure
                importManager.isProcessing = false
            }
            return
        }

        defer {
            url.stopAccessingSecurityScopedResource()
        }

        do {
            let data = try Data(contentsOf: url)
            let parser = OPMLParser()
            let opmlFeeds = try parser.parse(data: data)

            let feedManager = FeedManager(modelContext: modelContext)

            var successCount = 0
            var errorCount = 0
            var skippedCount = 0
            var errorMessages: [String] = []

            await MainActor.run {
                importManager.importTotal = opmlFeeds.count
                importManager.importProgress = 0
            }

            for (index, opmlFeed) in opmlFeeds.enumerated() {
                await MainActor.run {
                    importManager.importProgress = index + 1
                }

                do {
                    let feedURL = opmlFeed.url
                    let descriptor = FetchDescriptor<RSSFeed>(
                        predicate: #Predicate { $0.url == feedURL }
                    )
                    if let _ = try? modelContext.fetch(descriptor).first {
                        skippedCount += 1
                        continue
                    }

                    _ = try await feedManager.addFeed(url: opmlFeed.url, folder: nil)
                    successCount += 1
                } catch {
                    errorCount += 1
                    let errorMsg = "'\(opmlFeed.title)': \(error.localizedDescription)"
                    errorMessages.append(errorMsg)
                }
            }

            await MainActor.run {
                var result = String(localized: "\(successCount) Feeds importiert")
                if skippedCount > 0 {
                    result += "\n" + String(localized: "\(skippedCount) Duplikate übersprungen")
                }
                if errorCount > 0 {
                    result += "\n" + String(localized: "\(errorCount) Feeds fehlgeschlagen")

                    // Create downloadable error log file
                    importManager.errorLogFileURL = ImportLogExporter.createLogFile(
                        successCount: successCount,
                        errorCount: errorCount,
                        errors: errorMessages
                    )
                } else {
                    // Clear any previous error log
                    importManager.errorLogFileURL = nil
                }
                importManager.importResult = result
                if errorCount > 0 {
                    importManager.importOutcome = .failure
                } else if skippedCount > 0 {
                    importManager.importOutcome = .warning
                } else {
                    importManager.importOutcome = .success
                }
                importManager.isProcessing = false
            }

        } catch {
            await MainActor.run {
                importManager.importResult = "Fehler: \(error.localizedDescription)"
                importManager.importOutcome = .failure
                importManager.isProcessing = false
            }
        }
    }
}
