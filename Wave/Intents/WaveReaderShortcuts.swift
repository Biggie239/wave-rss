import AppIntents

/// Registers Wave's App Shortcuts — the subset of intents exposed to Siri and
/// the Shortcuts app with pre-built phrases.
///
/// **Where the translations live:** the phrases below are the German source
/// strings only. Their English, Spanish, and French equivalents live in
/// `Wave/AppShortcuts.xcstrings` — App Shortcuts phrases are *not* part of
/// `Localizable.xcstrings` and need that separate, exactly-named catalog.
/// Each entry is keyed by the first German phrase of its `AppShortcut` and
/// holds a `stringSet` per language, so a language can offer several spoken
/// variants. Every phrase must contain `${applicationName}`.
///
/// **Why no unit tests?** `AppShortcutsProvider` is a pure compile-time
/// declaration: the system validates phrases at build time via
/// `appintentsmetadataprocessor`. There is no runtime behaviour to assert on,
/// so a unit test would only duplicate what the compiler and metadata processor
/// already enforce. The localized phrases are equally unreachable at runtime —
/// they are compiled into `<lang>.lproj/nlu.appintents/nlu.lzfse` in the product,
/// not into a readable bundle resource. Verification is therefore: build, then
/// inspect those per-language NLU models (see the PR that introduced the
/// catalog), plus a spoken check on device.
///
/// **Why `MarkAsReadIntent` and `SaveArticleIntent` are absent:**
/// Those two intents are Shortcuts-app / automation primitives — useful when
/// a user explicitly builds a workflow, but not something they would trigger
/// by voice. Exposing them as spoken shortcuts would add noise without value.
struct WaveReaderShortcuts: AppShortcutsProvider {

    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowUnreadIntent(),
            phrases: [
                "Was gibt's Neues in \(.applicationName)",
                "Zeig mir Ungelesenes in \(.applicationName)"
            ],
            shortTitle: "Ungelesenes",
            systemImageName: "tray.full"
        )
        AppShortcut(
            intent: SummarizeArticleIntent(),
            phrases: [
                "Fass einen Artikel in \(.applicationName) zusammen"
            ],
            shortTitle: "Zusammenfassen",
            systemImageName: "text.append"
        )
        AppShortcut(
            intent: TranslateArticleIntent(),
            phrases: [
                "Übersetze einen Artikel in \(.applicationName)"
            ],
            shortTitle: "Übersetzen",
            systemImageName: "translate"
        )
        AppShortcut(
            intent: AddFeedIntent(),
            phrases: [
                "Füge einen Feed in \(.applicationName) hinzu"
            ],
            shortTitle: "Feed hinzufügen",
            systemImageName: "plus.circle"
        )
    }
}
