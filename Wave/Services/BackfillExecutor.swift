import Foundation
import SwiftData

/// Owns a background `ModelContext` so the duplicate-article backfill runs
/// entirely off the MainActor. Spawned once per process from
/// `WaveApp.launchBackfillIfNeeded()` after the first scene appears.
///
/// `@ModelActor` synthesises an `init(modelContainer:)` that creates a new
/// `ModelContext` on the actor's own (non-main) executor. The `modelContext`
/// property is actor-isolated, so all SwiftData operations inside `run()`
/// stay off the MainActor and the first frame is not blocked by the
/// dedup fetch + save.
@ModelActor
actor BackfillExecutor {
    func run() {
        DuplicateArticleBackfillManager.runIfNeeded(modelContext: modelContext)
    }
}
