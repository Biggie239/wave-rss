import AppIntents

// MARK: - Shared intent error type

/// Errors surfaced to the system from the mutation intents
/// (`MarkAsReadIntent`, `SaveArticleIntent`, `AddFeedIntent`).
///
/// Conforming to `CustomLocalizedStringResourceConvertible` lets Siri and
/// Shortcuts speak or display the localised German message automatically when
/// an intent throws.
enum IntentsError: Error, CustomLocalizedStringResourceConvertible {
    /// An article parameter could not be resolved in the store.
    case articleNotFound
    /// A feed could not be added (e.g. store-level persistence error).
    case feedCouldNotBeAdded
    /// The supplied URL is not a valid feed address (wrong scheme, no host, etc.).
    /// Distinct from `feedCouldNotBeAdded`: the user must fix the URL, not retry.
    case invalidFeedURL
    /// The store failed for a reason other than a missing article
    /// (e.g. a persistence error) — must not masquerade as "not found".
    case actionFailed

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .articleNotFound:
            return "Artikel nicht gefunden."
        case .feedCouldNotBeAdded:
            return "Der Feed konnte nicht hinzugefügt werden."
        case .invalidFeedURL:
            return "Das ist keine gültige Feed-Adresse. Bitte nutze einen http(s)-Link."
        case .actionFailed:
            return "Die Aktion konnte nicht ausgeführt werden. Versuche es später erneut."
        }
    }
}
