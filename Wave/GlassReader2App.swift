import AppIntents

// Keeps an explicit AppIntents dependency so metadata extraction
// does not emit a spurious "No AppIntents.framework dependency found" warning.
enum IntentMetadataMarker {}
