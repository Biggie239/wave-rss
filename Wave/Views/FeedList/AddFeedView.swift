import SwiftUI
import SwiftData

struct AddFeedView: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query private var existingFeeds: [RSSFeed]

    @State private var feedURL = ""
    @State private var selectedFolder: Folder?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selectedCategory: String? = nil
    @State private var addingRecommendation: String? = nil
    @AppStorage(Constants.UserDefaultsKeys.recommendedFeedsIncludeEnglish) private var includesEnglishFeeds = false

    private var categories: [FeedCategory] {
        FeedRecommendationService.loadRecommendations(includingEnglish: includesEnglishFeeds)
    }

    private var existingFeedURLs: Set<String> {
        Set(existingFeeds.map { $0.url.absoluteString })
    }

    private var filteredRecommendations: [FeedCategory] {
        if let selectedCategory {
            return categories.filter { $0.name == selectedCategory }
        }
        return categories
    }

    var body: some View {
        NavigationStack {
            ZStack {
                WaveBackground()

                ScrollView {
                    VStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Neuen Feed hinzufügen")
                                .font(.title.bold())

                            Text("Gib die URL eines RSS- oder Atom-Feeds ein")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        GlassTextField("Feed-URL", text: $feedURL, icon: "link")
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        if !folders.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Ordner (Optional)")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        FolderChip(
                                            name: "Keiner",
                                            color: nil,
                                            isSelected: selectedFolder == nil
                                        ) {
                                            selectedFolder = nil
                                        }

                                        ForEach(folders) { folder in
                                            FolderChip(
                                                name: folder.name,
                                                color: folder.colorHex,
                                                isSelected: selectedFolder?.id == folder.id
                                            ) {
                                                selectedFolder = folder
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.red)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .glassCard()
                        }

                        Button {
                            Task {
                                await addFeed()
                            }
                        } label: {
                            if isLoading {
                                ProgressView()
                                    .progressViewStyle(.circular)
                            } else {
                                Text("Feed hinzufügen")
                                    .font(.headline)
                            }
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(feedURL.isEmpty || isLoading ? .gray : waveAccentFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .disabled(feedURL.isEmpty || isLoading)

                        // Recommendations
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Empfohlene Feeds")
                                .font(.headline)

                            if FeedRecommendationService.offersEnglishAddition {
                                EnglishFeedsToggle(isOn: $includesEnglishFeeds)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    Button {
                                        selectedCategory = nil
                                    } label: {
                                        Text("Alle")
                                            .font(.footnote.weight(.medium))
                                            .foregroundStyle(selectedCategory == nil ? .white : .primary)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 7)
                                            .background {
                                                if selectedCategory == nil {
                                                    RoundedRectangle(cornerRadius: 16)
                                                        .fill(waveAccentFill)
                                                } else {
                                                    RoundedRectangle(cornerRadius: 16)
                                                        .fill(.clear)
                                                        .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: 16))
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)

                                    ForEach(categories) { category in
                                        Button {
                                            selectedCategory = category.name
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: category.icon)
                                                    .font(.caption2)
                                                Text(category.displayName)
                                                    .font(.footnote.weight(.medium))
                                            }
                                            .foregroundStyle(selectedCategory == category.name ? .white : .primary)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 7)
                                            .background {
                                                if selectedCategory == category.name {
                                                    RoundedRectangle(cornerRadius: 16)
                                                        .fill(LinearGradient(colors: category.gradient, startPoint: .leading, endPoint: .trailing))
                                                } else {
                                                    RoundedRectangle(cornerRadius: 16)
                                                        .fill(.clear)
                                                        .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: 16))
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            VStack(spacing: 8) {
                                ForEach(filteredRecommendations) { category in
                                    ForEach(category.feeds, id: \.url) { feed in
                                        let isAdded = existingFeedURLs.contains(feed.url)
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(feed.title)
                                                    .font(.subheadline.weight(.medium))
                                                Text(feed.description)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }

                                            Spacer()

                                            if isAdded {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundStyle(.green)
                                            } else if addingRecommendation == feed.url {
                                                ProgressView()
                                                    .progressViewStyle(.circular)
                                                    .scaleEffect(0.8)
                                            } else {
                                                Button {
                                                    Task {
                                                        await addRecommendedFeed(url: feed.url)
                                                    }
                                                } label: {
                                                    Image(systemName: "plus.circle.fill")
                                                        .font(.title2)
                                                        .foregroundStyle(DesignTokens.Colors.accent)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.vertical, 6)
                                        .padding(.horizontal, 12)
                                        .glassCard()
                                    }
                                }
                            }
                        }
                    }
                    .padding()
                    .padding(.bottom, 20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(id: "addfeed.cancel", placement: .cancellationAction) {
                    Button("Abbrechen") {
                        dismiss()
                    }
                }
                ToolbarItem(id: "addfeed.done", placement: .confirmationAction) {
                    Button("Fertig") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func addFeed() async {
        // Centralized validation — http→https upgrade, scheme allowlist,
        // host required. Surfaces precise errors instead of the previous
        // generic "Ungültige URL".
        let url: URL
        do {
            url = try FeedURLValidator.normalize(feedURL)
        } catch let error as FeedURLValidator.ValidationError {
            errorMessage = error.errorDescription
            return
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        isLoading = true
        errorMessage = nil

        let feedManager = FeedManager(modelContext: modelContext)

        do {
            _ = try await feedManager.addFeed(url: url, folder: selectedFolder)
            dismiss()
        } catch {
            errorMessage = FeedError.classify(error).errorDescription
                ?? error.localizedDescription
            isLoading = false
        }
    }

    private func addRecommendedFeed(url urlString: String) async {
        // Recommendation strings come from our own RecommendedFeeds.json,
        // but route them through the validator anyway so the upgrade /
        // host-presence rules are enforced consistently and any future
        // typo in the catalog fails loudly instead of silently dropping.
        guard let url = try? FeedURLValidator.normalize(urlString) else { return }
        addingRecommendation = urlString

        let feedManager = FeedManager(modelContext: modelContext)

        do {
            _ = try await feedManager.addFeed(url: url, folder: nil)
        } catch {
            // Route through `FeedError.classify` so the user sees the
            // same headline + recovery hint they'd get from a manual
            // refresh failure (e.g. "Ungültiger Feed" instead of the
            // raw "Konnte den Feed nicht verarbeiten" parser line).
            errorMessage = FeedError.classify(error).errorDescription
                ?? error.localizedDescription
        }
        addingRecommendation = nil
    }
}
