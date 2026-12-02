import SwiftUI
import SwiftData

@Model
final class RSSFeed: Hashable {
    var id: UUID = UUID()
    var title: String = ""
    var url: URL = URL(string: "about:blank") ?? URL(fileURLWithPath: "/")
    var siteURL: URL?
    var feedDescription: String?
    var lastFetchDate: Date?
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    var autoExtractFullContent: Bool = false
    var faviconURL: URL?
    var faviconLastAttempt: Date?

    /// Whether this feed's articles should appear in the Home tab
    var showInHome: Bool = true

    var folder: Folder?

    init(title: String, url: URL, siteURL: URL? = nil, folder: Folder? = nil) {
        self.id = UUID()
        self.title = title
        self.url = url
        self.siteURL = siteURL
        self.sortOrder = 0
        self.createdAt = Date()
        self.folder = folder
        self.autoExtractFullContent = false
        self.faviconURL = nil
        self.faviconLastAttempt = nil
        self.showInHome = true
    }

    static func == (lhs: RSSFeed, rhs: RSSFeed) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
