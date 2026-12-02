import OSLog

nonisolated extension Logger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.buildingvibes.Wave"

    static let feed = Logger(subsystem: subsystem, category: "Feed")
    static let reader = Logger(subsystem: subsystem, category: "Reader")
    static let background = Logger(subsystem: subsystem, category: "BackgroundRefresh")
    static let icloud = Logger(subsystem: subsystem, category: "iCloud")
    static let auth = Logger(subsystem: subsystem, category: "Authentication")
    static let offline = Logger(subsystem: subsystem, category: "Offline")
    static let badge = Logger(subsystem: subsystem, category: "Badge")
    static let intents = Logger(subsystem: subsystem, category: "AppIntents")
    static let persistence = Logger(subsystem: subsystem, category: "Persistence")
}
