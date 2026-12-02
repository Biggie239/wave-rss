import Foundation

/// Service for creating downloadable OPML import error log files
struct ImportLogExporter {

    /// Creates a log file with import results and errors
    /// - Parameters:
    ///   - successCount: Number of feeds successfully imported
    ///   - errorCount: Number of feeds that failed to import
    ///   - errors: Array of error messages with feed URLs
    ///   - importDate: Date of the import (defaults to now)
    /// - Returns: URL to the created log file, or nil if creation failed
    static func createLogFile(
        successCount: Int,
        errorCount: Int,
        errors: [String],
        importDate: Date = Date()
    ) -> URL? {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = dateFormatter.string(from: importDate)

        let displayFormatter = DateFormatter()
        displayFormatter.dateStyle = .long
        displayFormatter.timeStyle = .medium
        displayFormatter.locale = Locale(identifier: "de_DE")
        let displayDate = displayFormatter.string(from: importDate)

        var logContent = """
        ========================================
        OPML Import Log - Wave Reader
        ========================================

        Datum: \(displayDate)

        ZUSAMMENFASSUNG
        ----------------------------------------
        Erfolgreich importiert: \(successCount) Feed(s)
        Fehlgeschlagen: \(errorCount) Feed(s)

        """

        if !errors.isEmpty {
            logContent += """

            ========================================
            FEHLER DETAILS
            ========================================

            """

            for (index, error) in errors.enumerated() {
                logContent += """
                [\(index + 1)] \(error)

                """
            }
        }

        logContent += """

        ----------------------------------------
        Generiert von Wave Reader
        https://buildingvibes.de/wave
        ----------------------------------------
        """

        // Create file in temporary directory
        let fileName = "wave-import-log-\(timestamp).txt"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        do {
            try logContent.write(to: tempURL, atomically: true, encoding: .utf8)
            // Verify file exists
            guard FileManager.default.fileExists(atPath: tempURL.path) else { return nil }
            return tempURL
        } catch {
            return nil
        }
    }
}
