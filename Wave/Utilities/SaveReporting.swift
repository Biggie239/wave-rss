import Foundation
import Observation
import OSLog
import SwiftData
import SwiftUI

/// Shows one calm notice when a change the person made could not be saved
/// (B-076). Before, 27 save calls dropped such failures silently.
///
/// One instance per window (`ContentView` owns it and puts it in the
/// environment), so a failure is only shown in the window where the person
/// acted, and confirming it there does not clear another window.
@MainActor
@Observable
final class SaveFailureCenter {
    private(set) var isShowingFailure = false

    /// Pause before the notice appears, so a confirmation dialog that is
    /// still closing (e.g. "Feed löschen?") does not swallow it.
    private let presentationDelay: Duration
    /// Injectable so tests control the pause instead of waiting real time.
    private let sleep: @Sendable (Duration) async throws -> Void
    private var pendingPresentation: Task<Void, Never>?

    init(
        presentationDelay: Duration = .milliseconds(450),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.presentationDelay = presentationDelay
        self.sleep = sleep
    }

    nonisolated deinit { }

    func report() {
        guard pendingPresentation == nil, !isShowingFailure else { return }
        pendingPresentation = Task { [weak self, presentationDelay, sleep] in
            do {
                try await sleep(presentationDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.pendingPresentation = nil
            self.isShowingFailure = true
        }
    }

    func dismiss() {
        pendingPresentation?.cancel()
        pendingPresentation = nil
        isShowingFailure = false
    }
}

/// Who caused a save, which decides whether a failure is shown.
nonisolated enum SaveOrigin: Sendable {
    /// The person just did something (delete, move, sort, toggle): a
    /// failure is logged and shown in that window.
    case userAction
    /// Automatic work (refresh, progress, images, stats, counters): a
    /// failure is logged only; the next save retries.
    case background
}

/// The one way to save where a failure used to be swallowed with `try?`.
enum SaveReporting {
    /// Runs `save`, logs a failure and, for user actions, reports it to
    /// `center` (the acting window's). Returns whether the save succeeded.
    @MainActor
    @discardableResult
    static func perform(
        _ origin: SaveOrigin,
        _ action: StaticString,
        center: SaveFailureCenter?,
        save: () throws -> Void
    ) -> Bool {
        do {
            #if DEBUG
            // Lets the notice be checked on a simulator, where a real save
            // failure cannot be forced.
            if origin == .userAction, ProcessInfo.processInfo.arguments.contains(simulateFailureArgument) {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            #endif
            try save()
            return true
        } catch {
            Logger.persistence.error("Save failed (\(String(describing: action), privacy: .public)): \(String(describing: error), privacy: .private)")
            if origin == .userAction {
                center?.report()
            }
            return false
        }
    }

    #if DEBUG
    static let simulateFailureArgument = "WAVE_SIMULATE_SAVE_FAILURE"
    #endif
}

extension ModelContext {
    /// `save()` that never fails silently (B-076). See `SaveReporting`.
    @MainActor
    @discardableResult
    func save(_ origin: SaveOrigin, _ action: StaticString, center: SaveFailureCenter? = nil) -> Bool {
        SaveReporting.perform(origin, action, center: center) { try save() }
    }
}

extension View {
    /// The window's notice for failed saves (B-076). Attached once per
    /// window at the root, which also provides the center to every screen.
    func saveFailureAlert(_ center: SaveFailureCenter) -> some View {
        environment(center)
            .alert(
                "Änderung nicht gespeichert",
                isPresented: Binding(
                    get: { center.isShowingFailure },
                    set: { if !$0 { center.dismiss() } }
                )
            ) {
                Button("OK", role: .cancel) { center.dismiss() }
            } message: {
                Text("Wave konnte deine letzte Änderung nicht speichern. Versuche es noch einmal. Hilft das nicht, schaffe freien Speicherplatz auf dem Gerät.")
            }
    }
}
