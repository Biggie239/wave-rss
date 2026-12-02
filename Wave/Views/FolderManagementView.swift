import SwiftUI
import SwiftData

// MARK: - Folder Management View
// Settings-style List design for clean, native iOS look

struct FolderManagementView: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query private var feedLocalStates: [FeedLocalState]
    @State private var showAddFolder = false
    @State private var folderToEdit: Folder?
    @State private var folderToDelete: Folder?
    @State private var showDeleteConfirmation = false
    @State private var editMode: EditMode = .inactive
    @State private var persistenceErrorMessage: String?

    var body: some View {
        ZStack {
            WaveBackground()

            if folders.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "folder")
                        .font(.system(size: 48))
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                    Text("Keine Ordner")
                        .font(.title3.weight(.semibold))
                    Text("Erstelle Ordner, um deine Feeds zu organisieren")
                        .font(.subheadline)
                        .foregroundStyle(DesignTokens.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)

                    Button {
                        showAddFolder = true
                    } label: {
                        Label("Ordner erstellen", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(DesignTokens.Colors.onAccent)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .background(waveAccentFill, in: Capsule())
                    }
                    .padding(.top, 8)
                }
                .padding()
            } else {
                List {
                    ForEach(folders) { folder in
                        folderManagementRow(folder)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.visible)
                            .contextMenu {
                                Button {
                                    folderToEdit = folder
                                } label: {
                                    Label("Bearbeiten", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    folderToDelete = folder
                                    showDeleteConfirmation = true
                                } label: {
                                    Label("Löschen", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    folderToDelete = folder
                                    showDeleteConfirmation = true
                                } label: {
                                    Label("Löschen", systemImage: "trash")
                                }
                                Button {
                                    folderToEdit = folder
                                } label: {
                                    Label("Bearbeiten", systemImage: "pencil")
                                }
                                .tint(DesignTokens.Colors.accent)
                            }
                    }
                    .onMove(perform: moveFolders)
                    .onDelete { indexSet in
                        // Edit-mode red-minus → Delete: confirm one row at a time.
                        for index in indexSet.sorted().reversed() where folders.indices.contains(index) {
                            folderToDelete = folders[index]
                            showDeleteConfirmation = true
                            break
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle(String(localized: "Ordner verwalten"))
        .environment(\.editMode, $editMode)
        .toolbar {
            ToolbarItem(id: "foldermgmt.add", placement: .primaryAction) {
                Button {
                    showAddFolder = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(String(localized: "Ordner erstellen"))
            }

            if !folders.isEmpty {
                ToolbarItem(id: "foldermgmt.edit", placement: .topBarLeading) {
                    Button(editMode.isEditing ? String(localized: "Fertig") : String(localized: "Bearbeiten")) {
                        withAnimation(DesignTokens.Animation.spring) {
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                    }
                }
            }
        }
        .onChange(of: folders.isEmpty) { _, isEmpty in
            if isEmpty, editMode.isEditing {
                editMode = .inactive
            }
        }
        .sheet(isPresented: $showAddFolder) {
            FolderEditorView(mode: .create)
                .waveSheetPresentationStyle()
        }
        .sheet(item: $folderToEdit) { folder in
            FolderEditorView(mode: .edit(folder))
                .waveSheetPresentationStyle()
        }
        .alert("Ordner löschen?", isPresented: $showDeleteConfirmation, presenting: folderToDelete) { folder in
            Button("Abbrechen", role: .cancel) { }
            Button("Löschen", role: .destructive) {
                deleteFolder(folder)
            }
        } message: { folder in
            Text("Möchtest du '\(folder.name)' wirklich löschen? Feeds in diesem Ordner werden nicht gelöscht.")
        }
        .alert(String(localized: "Fehler"), item: $persistenceErrorMessage) { _ in
            Button("OK", role: .cancel) { }
        } message: { message in
            Text(message)
        }
    }

    @ViewBuilder
    private func folderManagementRow(_ folder: Folder) -> some View {
        let row = FolderManagementListRow(
            folder: folder,
            unreadCount: FeedLocalUnread.folderSum(
                folder,
                counts: FeedLocalUnread.countsByFeedID(feedLocalStates)
            ),
            showsDisclosureChevron: !editMode.isEditing
        )
        // Plain rows in edit mode so red-minus / reorder handles work (F-012).
        if editMode.isEditing {
            row
        } else {
            Button {
                folderToEdit = folder
            } label: {
                row
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(localized: "Doppeltippen zum Bearbeiten"))
        }
    }

    private func deleteFolder(_ folder: Folder) {
        withAnimation(DesignTokens.Animation.spring) {
            do {
                try FolderService(modelContext: modelContext).deleteFolder(folder)
            } catch {
                modelContext.rollback()
                persistenceErrorMessage = String(localized: "Löschen fehlgeschlagen. Bitte erneut versuchen.")
            }
        }
    }

    private func moveFolders(from source: IndexSet, to destination: Int) {
        do {
            try FolderService(modelContext: modelContext)
                .reorderFolders(from: source, to: destination, within: Array(folders))
        } catch {
            modelContext.rollback()
            persistenceErrorMessage = String(localized: "Sortieren fehlgeschlagen. Bitte erneut versuchen.")
        }
    }
}

// MARK: - Folder Management List Row

struct FolderManagementListRow: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    let folder: Folder
    let unreadCount: Int
    var showsDisclosureChevron: Bool = true
    @ScaledMetric(relativeTo: .body) private var iconTileSize: CGFloat = 32

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.body)
                .foregroundStyle(Color(hex: folder.colorHex))
                .frame(width: iconTileSize, height: iconTileSize)
                .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(.subheadline)
                    .foregroundStyle(.primary)

                Text("\(folder.feeds?.count ?? 0) Feeds")
                    .font(.caption)
                    .foregroundStyle(DesignTokens.Colors.textSecondary)
            }

            Spacer()

            if unreadCount > 0 {
                Text(verbatim: "\(unreadCount)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.onAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(waveAccentFill)
                    .clipShape(Capsule())
            }

            if showsDisclosureChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(folderAccessibilityLabel)
    }

    private var folderAccessibilityLabel: String {
        let feedCount = folder.feeds?.count ?? 0
        let feeds = String(localized: "\(feedCount) Feeds")
        if unreadCount > 0 {
            return "\(folder.name), \(feeds), \(unreadCount) \(String(localized: "ungelesen"))"
        }
        return "\(folder.name), \(feeds)"
    }
}

// MARK: - Folder Editor (create + edit)

enum FolderEditorMode {
    case create
    case edit(Folder)

    var isEditing: Bool {
        if case .edit = self { return true }
        return false
    }
}

struct FolderEditorView: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    @ScaledMetric(relativeTo: .body) private var previewIconWidth: CGFloat = 32
    let mode: FolderEditorMode

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var folderName = ""
    @State private var selectedColor = FolderColor.blue
    @State private var didPrefill = false
    @State private var saveErrorMessage: String?

    private var trimmedName: String {
        folderName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool { !trimmedName.isEmpty }

    var body: some View {
        NavigationStack {
            ZStack {
                WaveBackground()

                ScrollView {
                    VStack(spacing: 24) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(mode.isEditing
                                 ? String(localized: "Ordner bearbeiten")
                                 : String(localized: "Neuer Ordner"))
                                .font(.title.bold())
                            Text(mode.isEditing
                                 ? String(localized: "Name und Farbe dieses Ordners ändern")
                                 : String(localized: "Erstelle einen Ordner, um deine Feeds zu organisieren"))
                                .font(.subheadline)
                                .foregroundStyle(DesignTokens.Colors.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Name")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DesignTokens.Colors.textSecondary)

                            GlassTextField("Ordnername", text: $folderName, icon: "folder")
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            Text("Farbe")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DesignTokens.Colors.textSecondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 50))], spacing: 12) {
                                ForEach(FolderColor.allCases, id: \.self) { color in
                                    Button {
                                        withAnimation(DesignTokens.Animation.spring) {
                                            selectedColor = color
                                        }
                                    } label: {
                                        Circle()
                                            .fill(Color(hex: color.hex))
                                            .frame(width: 50, height: 50)
                                            .overlay {
                                                if selectedColor == color {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 18, weight: .bold))
                                                        .foregroundStyle(color.glyphColor)
                                                }
                                            }
                                            .overlay {
                                                Circle()
                                                    .strokeBorder(
                                                        Color.primary.opacity(selectedColor == color ? 0.35 : 0),
                                                        lineWidth: 2
                                                    )
                                                    .frame(width: 56, height: 56)
                                            }
                                            .shadow(
                                                color: selectedColor == color
                                                    ? Color(hex: color.hex).opacity(0.5)
                                                    : .clear,
                                                radius: 8
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(color.accessibilityName)
                                    .accessibilityAddTraits(selectedColor == color ? [.isSelected, .isButton] : .isButton)
                                }
                            }
                            .padding()
                            .glassCard(padding: false)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel(String(localized: "Farbe"))
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Vorschau")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(DesignTokens.Colors.textSecondary)

                            HStack(spacing: 12) {
                                Image(systemName: "folder.fill")
                                    .font(.body)
                                    .foregroundStyle(Color(hex: selectedColor.hex))
                                    .frame(width: previewIconWidth)

                                Text(folderName.isEmpty ? String(localized: "Ordnername") : folderName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(folderName.isEmpty ? DesignTokens.Colors.textSecondary : .primary)

                                Spacer()
                            }
                            .padding(12)
                            .glassCard(padding: false)
                            .accessibilityElement(children: .combine)
                        }

                        Button {
                            save()
                        } label: {
                            Text(mode.isEditing
                                 ? String(localized: "Speichern")
                                 : String(localized: "Ordner erstellen"))
                                .font(.headline)
                                .foregroundStyle(DesignTokens.Colors.onAccent)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(canSave ? waveAccentFill : Color.gray)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(!canSave)
                    }
                    .padding()
                    .padding(.bottom, 20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(id: "foldereditor.cancel", placement: .cancellationAction) {
                    Button("Abbrechen") {
                        dismiss()
                    }
                }
            }
            .alert(String(localized: "Fehler"), item: $saveErrorMessage) { _ in
                Button("OK", role: .cancel) { }
            } message: { message in
                Text(message)
            }
            .onAppear {
                guard !didPrefill else { return }
                didPrefill = true
                if case .edit(let folder) = mode {
                    folderName = folder.name
                    selectedColor = FolderColor.matching(hex: folder.colorHex)
                }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        let service = FolderService(modelContext: modelContext)
        do {
            switch mode {
            case .create:
                _ = try service.createFolder(name: trimmedName, colorHex: selectedColor.hex)
            case .edit(let folder):
                try service.updateFolder(folder, name: trimmedName, colorHex: selectedColor.hex)
            }
            dismiss()
        } catch {
            modelContext.rollback()
            saveErrorMessage = String(localized: "Speichern fehlgeschlagen. Bitte erneut versuchen.")
        }
    }
}

/// Back-compat alias used by older call sites / previews.
typealias AddFolderView = FolderEditorView

extension AddFolderView {
    init() {
        self.init(mode: .create)
    }
}

// MARK: - Folder Colors

enum FolderColor: String, CaseIterable {
    case blue, green, orange, red, purple, pink, yellow, teal

    var hex: String {
        switch self {
        case .blue: return "007AFF"
        case .green: return "34C759"
        case .orange: return "FF9500"
        case .red: return "FF3B30"
        case .purple: return "AF52DE"
        case .pink: return "FF2D55"
        case .yellow: return "FFCC00"
        case .teal: return "5AC8FA"
        }
    }

    var accessibilityName: String {
        switch self {
        case .blue: return String(localized: "Blau")
        case .green: return String(localized: "Grün")
        case .orange: return String(localized: "Orange")
        case .red: return String(localized: "Rot")
        case .purple: return String(localized: "Lila")
        case .pink: return String(localized: "Pink")
        case .yellow: return String(localized: "Gelb")
        case .teal: return String(localized: "Petrol")
        }
    }

    /// Relative luminance of the fill (0…1). Used for glyph contrast.
    var relativeLuminance: Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return 0 }
        func channel(_ shift: Int) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255.0
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    /// Checkmark / glyph color that stays ≥4.5:1 on this fill (white fails on yellow/teal/green/orange).
    var glyphColor: Color {
        relativeLuminance > 0.40 ? Color(hex: "1C1C1E") : .white
    }

    static func matching(hex: String) -> FolderColor {
        let normalized = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .uppercased()
        return allCases.first { $0.hex.uppercased() == normalized } ?? .blue
    }
}

// MARK: - Preview

#Preview("Manage") {
    NavigationStack {
        FolderManagementView()
    }
}

#Preview("Create") {
    FolderEditorView(mode: .create)
}
