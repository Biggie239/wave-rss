import Foundation
import SwiftData
import Observation
import os

// MARK: - Offline Manager

@Observable
@MainActor
class OfflineManager {
    private let modelContext: ModelContext
    private let fileManager = FileManager.default

    // Storage path for cached articles
    private var cacheDirectory: URL {
        let paths = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)
        let cacheDir = paths[0].appendingPathComponent("OfflineArticles")

        // Create directory if it doesn't exist
        if !fileManager.fileExists(atPath: cacheDir.path) {
            try? fileManager.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        }

        return cacheDir
    }

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional.
    nonisolated deinit { }

    // MARK: - Download Article

    func downloadArticle(_ article: Article) async throws {
        // Skip if already downloaded
        guard !article.isDownloaded else { return }

        // Download full content if not present.
        // Routed through `HTMLFetcher` for parity with the Reader's
        // live-extraction path: same Mobile-Safari User-Agent (some
        // publishers 403 the default URLSession UA), same tracking-
        // parameter strip on the URL, same charset-aware decoding,
        // and a 15s timeout that fails fast on dead servers. Closes
        // the audit Data Layer finding "Offline-Download nutzt nicht
        // dieselbe Fetch-/Decode-Pipeline wie Reader-Extraction".
        if article.fullContent == nil {
            let fetched = try await HTMLFetcher().fetch(article.url)
            let payload = try await ArticleExtractor.extractOffMain(
                .init(
                    html: fetched.html,
                    sourceURL: article.url,
                    feedContentEncoded: article.contentEncoded,
                    feedSummary: article.summary,
                    articleTitle: article.title,
                    extractHighResImage: false
                )
            )
            article.fullContent = payload.result.content.isEmpty ? nil : payload.result.content
        }

        // Download and cache images
        if let imageURL = article.imageURL {
            let imagePath = try await downloadImage(from: imageURL, for: article)
            article.cachedImagePath = imagePath
        }

        // Mark as downloaded
        article.isDownloaded = true
        article.downloadedAt = Date()

        try modelContext.save()
    }

    // MARK: - Download Image

    /// Image fetch through `HTTPSEnforcingURLSession.shared` (same session
    /// HTMLFetcher uses) with an explicit 15s timeout and HTTP-status
    /// validation. Closes the audit add-on "Bilddownload mit Timeout /
    /// HTTP status validation härten".
    private func downloadImage(from url: URL, for article: Article) async throws -> String {
        // Feeds still hand out `http://` image URLs; ATS blocks those (B-046).
        let secureURL = FeedSubscriptionService.upgradedToHTTPS(url) ?? url
        var request = URLRequest(url: secureURL, timeoutInterval: 15)
        request.setValue(HTMLFetcher.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await HTTPSEnforcingURLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw OfflineImageError.unexpectedStatus(http.statusCode)
        }
        guard !data.isEmpty else {
            throw OfflineImageError.emptyBody
        }

        // Generate filename from article ID and URL extension
        let fileExtension = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
        let filename = "\(article.id.uuidString).\(fileExtension)"
        let fileURL = cacheDirectory.appendingPathComponent(filename)

        // Save image data
        try data.write(to: fileURL)

        return fileURL.path
    }

    // MARK: - Clear Cache

    func clearAllCache() throws {
        Logger.offline.info("Clearing all offline cache")
        // Remove all cached files
        if fileManager.fileExists(atPath: cacheDirectory.path) {
            try fileManager.removeItem(at: cacheDirectory)
        }

        // Update all articles
        let descriptor = FetchDescriptor<Article>(
            predicate: #Predicate { $0.isDownloaded == true }
        )

        if let articles = try? modelContext.fetch(descriptor) {
            for article in articles {
                article.isDownloaded = false
                article.downloadedAt = nil
                article.cachedImagePath = nil
                article.fullContent = nil
            }
        }

        try modelContext.save()
    }

    // MARK: - Storage Management

    func getCachedSize() -> Int64 {
        guard fileManager.fileExists(atPath: cacheDirectory.path) else {
            return 0
        }

        var totalSize: Int64 = 0

        if let enumerator = fileManager.enumerator(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let fileURL as URL in enumerator {
                if let resourceValues = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
                   let fileSize = resourceValues.fileSize {
                    totalSize += Int64(fileSize)
                }
            }
        }

        return totalSize
    }

    func getDownloadedCount() -> Int {
        let descriptor = FetchDescriptor<Article>(
            predicate: #Predicate { $0.isDownloaded == true }
        )

        return (try? modelContext.fetchCount(descriptor)) ?? 0
    }

    // MARK: - Helper Methods

    func formatCacheSize() -> String {
        let bytes = getCachedSize()
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

// MARK: - Errors

enum OfflineImageError: Error {
    /// HTTP response with a non-2xx status code (e.g. 403, 404).
    case unexpectedStatus(Int)
    /// 2xx response with an empty body — treat as a failed download
    /// rather than caching a 0-byte placeholder image.
    case emptyBody
}
