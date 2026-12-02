import Foundation

@Observable
@MainActor
final class OPMLImportManager {
    static let shared = OPMLImportManager()
    private init() {}

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional.
    nonisolated deinit { }

    var isProcessing = false
    var importProgress: Int = 0
    var importTotal: Int = 0
    var importResult: String?
    var importOutcome: ImportOutcome?
    var errorLogFileURL: URL?
}

/// Outcome of the most recent OPML import. Drives the result styling in
/// ImportExportSettingsView independently of the (now localized) display
/// string — matching against localized copy would mis-style failures in
/// non-German locales.
enum ImportOutcome {
    /// All feeds imported, nothing skipped or failed.
    case success
    /// Duplicates were skipped, but no feed failed.
    case warning
    /// At least one feed failed, or the import could not start.
    case failure
}
