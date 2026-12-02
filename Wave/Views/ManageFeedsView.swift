import SwiftUI
import SwiftData

// MARK: - Manage Feeds View
// Settings-style List design for clean, native iOS look

struct ManageFeedsView: View {
    @Environment(SaveFailureCenter.self) private var saveFailures: SaveFailureCenter?
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RSSFeed.sortOrder) private var feeds: [RSSFeed]
    @Query private var allArticles: [Article]
    @Query private var feedLocalStates: [FeedLocalState]
    @State private var feedToDelete: RSSFeed?
    @State private var showDeleteConfirmation = false
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @State private var editMode: EditMode = .inactive

    private var articleCountByFeedID: [UUID: Int] {
        Dictionary(grouping: allArticles.compactMap { article -> (UUID, Article)? in
            guard let feedID = article.feedID else { return nil }
            return (feedID, article)
        }, by: { $0.0 }).mapValues { $0.count }
    }

    var body: some View {
        ZStack {
            WaveBackground()

            if feeds.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "newspaper")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                    Text("Keine Feeds")
                        .chromeFont(fontFamily, size: 20, weight: .semibold)
                    Text("Füge Feeds über den Feeds-Tab hinzu")
                        .chromeFont(fontFamily, size: 14)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            } else {
                List {
                    ForEach(feeds) { feed in
                        FeedManagementListRow(
                            feed: feed,
                            articleCount: articleCountByFeedID[feed.id] ?? 0,
                            unreadCount: FeedLocalUnread.countsByFeedID(feedLocalStates)[feed.id] ?? 0
                        )
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.visible)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    requestDelete(feed)
                                } label: {
                                    Label("Löschen", systemImage: "trash")
                                }
                            }
                    }
                    .onMove(perform: moveFeeds)
                    .onDelete { indexSet in
                        // Edit-mode red-minus → Delete: confirm one row at a time.
                        for index in indexSet.sorted().reversed() where feeds.indices.contains(index) {
                            requestDelete(feeds[index])
                            break
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, $editMode)
            }
        }
        .navigationTitle("Feeds verwalten")
        .toolbar {
            ToolbarItem(id: "managefeeds.edit", placement: .primaryAction) {
                if !feeds.isEmpty {
                    Button(editMode.isEditing ? String(localized: "Fertig") : String(localized: "Bearbeiten")) {
                        withAnimation(DesignTokens.Animation.spring) {
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                    }
                }
            }
        }
        .feedDeleteConfirmation(
            isPresented: $showDeleteConfirmation,
            feed: feedToDelete
        ) { feed in
            withAnimation(DesignTokens.Animation.spring) {
                _ = FeedDeletion.delete(feed, in: modelContext, center: saveFailures)
            }
            feedToDelete = nil
        }
        .onChange(of: feeds.isEmpty) { _, isEmpty in
            if isEmpty, editMode.isEditing {
                editMode = .inactive
            }
        }
    }

    private func requestDelete(_ feed: RSSFeed) {
        feedToDelete = feed
        showDeleteConfirmation = true
    }

    private func moveFeeds(from source: IndexSet, to destination: Int) {
        var feedsCopy = feeds
        feedsCopy.move(fromOffsets: source, toOffset: destination)

        for (index, feed) in feedsCopy.enumerated() {
            feed.sortOrder = index
        }
        modelContext.save(.userAction, "reorder feeds", center: saveFailures)
    }
}

// MARK: - Feed Management List Row
// Settings-style clean list row

struct FeedManagementListRow: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    let feed: RSSFeed
    let articleCount: Int
    let unreadCount: Int
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    var body: some View {
        HStack(spacing: 12) {
            FeedFaviconView(feed: feed, size: 32, cornerRadius: 8)

            // Title and article count
            VStack(alignment: .leading, spacing: 2) {
                Text(feed.title)
                    .chromeFont(fontFamily, size: 15)
                    .lineLimit(1)

                Text("\(articleCount) Artikel")
                    .chromeFont(fontFamily, size: 12)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Unread badge
            if unreadCount > 0 {
                Text(verbatim: "\(unreadCount)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(waveAccentFill)
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        ManageFeedsView()
    }
}
