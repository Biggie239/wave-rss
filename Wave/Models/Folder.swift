import SwiftUI
import SwiftData

@Model
final class Folder {
    var id: UUID = UUID()
    var name: String = ""
    var colorHex: String = "007AFF"
    var sortOrder: Int = 0
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \RSSFeed.folder)
    var feeds: [RSSFeed]?

    init(name: String, colorHex: String = "007AFF") {
        self.id = UUID()
        self.name = name
        self.colorHex = colorHex
        self.sortOrder = 0
        self.createdAt = Date()
    }
}
