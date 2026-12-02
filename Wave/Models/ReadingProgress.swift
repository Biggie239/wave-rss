import Foundation
import SwiftData

/// Tracks reading progress for articles, enabling "Continue Reading" functionality.
/// Stored locally on device.
@Model
final class ReadingProgress {
    private static let deviceIDDefaultsKey = "wave.readingProgress.deviceID"
    private static let cachedDeviceID: String = {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: deviceIDDefaultsKey), !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: deviceIDDefaultsKey)
        return generated
    }()

    var id: UUID = UUID()

    /// The article this progress belongs to.
    /// Default value is replaced during initialization.
    var articleID: UUID = UUID()

    /// Scroll position as percentage (0.0 - 1.0)
    var scrollPosition: Double = 0.0

    /// Last time this article was read
    var lastReadAt: Date = Date()

    /// Device identifier for conflict resolution
    var deviceID: String = ""

    /// Whether the article has been started but not finished
    var isInProgress: Bool {
        scrollPosition > 0.05 && scrollPosition < 0.95
    }

    /// Reading progress as percentage string (e.g., "65%")
    var progressPercentage: String {
        "\(Int(scrollPosition * 100))%"
    }

    init(articleID: UUID, scrollPosition: Double = 0.0) {
        self.id = UUID()
        self.articleID = articleID
        self.scrollPosition = scrollPosition
        self.lastReadAt = Date()
        self.deviceID = Self.cachedDeviceID
    }

    /// Update progress with new scroll position
    func updateProgress(_ position: Double) {
        self.scrollPosition = max(0, min(1, position))
        self.lastReadAt = Date()
        self.deviceID = Self.cachedDeviceID
    }
}
