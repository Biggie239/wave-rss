import SwiftUI

/// Home source-filter menu: Alle Feeds → Ordner → Feeds.
struct HomeFeedFilterControl: View {
    @Binding var selectedSourceFilter: HomeSourceFilter
    let foldersWithFeeds: [Folder]
    let homeFeeds: [RSSFeed]
    let fontFamily: ReaderFontFamily
    let glassNamespace: Namespace.ID
    let onChange: () -> Void

    private var selectedSourceName: String {
        selectedSourceFilter.displayName(feeds: homeFeeds, folders: foldersWithFeeds)
    }

    var body: some View {
        HStack {
            Menu {
                Button {
                    selectedSourceFilter = .all
                    onChange()
                } label: {
                    HStack {
                        Text("Alle Feeds")
                        if selectedSourceFilter == .all {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                if !foldersWithFeeds.isEmpty {
                    Divider()
                    Section(String(localized: "Ordner")) {
                        ForEach(foldersWithFeeds) { folder in
                            Button {
                                selectedSourceFilter = .folder(folder.id)
                                onChange()
                            } label: {
                                HStack {
                                    Label(folder.name, systemImage: "folder.fill")
                                    if selectedSourceFilter == .folder(folder.id) {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }

                if !homeFeeds.isEmpty {
                    Divider()
                    Section(String(localized: "Feeds")) {
                        ForEach(homeFeeds) { feed in
                            Button {
                                selectedSourceFilter = .feed(feed.id)
                                onChange()
                            } label: {
                                HStack {
                                    Text(feed.title)
                                    if selectedSourceFilter == .feed(feed.id) {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.subheadline)
                    Text(selectedSourceName)
                        .chromeFont(fontFamily, size: 15, weight: .medium)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .waveLiquidGlass(tier: .control, shape: Capsule())
                .waveGlassMorphID("home.feedFilter", in: glassNamespace)
            }
            .accessibilityLabel(String(localized: "Feed-Filter"))
            .accessibilityValue(selectedSourceName)

            Spacer()
        }
    }
}
