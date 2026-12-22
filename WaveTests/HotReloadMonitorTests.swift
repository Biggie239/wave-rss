#if DEBUG && os(iOS) && targetEnvironment(simulator)
import Foundation
import Testing
@testable import Wave

/// Ausblendregel der Hot-Reload-Statuspille: Ein Erfolg verschwindet nach seiner Anzeigedauer, ein
/// danach gemeldeter Fehler bleibt stehen, auch wenn der alte Timer abläuft.
@MainActor
struct HotReloadMonitorTests {
    private func makeMonitor() -> HotReloadMonitor {
        let monitor = HotReloadMonitor()
        monitor.successDisplayDuration = .milliseconds(50)
        return monitor
    }

    @Test("Erfolg blendet sich nach der Anzeigedauer aus")
    func successDisappears() async throws {
        let monitor = makeMonitor()
        monitor.apply(event: "reloaded", file: "/w/A.swift", millis: 420, message: "")
        #expect(monitor.status == .reloaded(file: "A.swift", seconds: 0.42))
        try await Task.sleep(for: .milliseconds(300))
        #expect(monitor.status == nil)
    }

    @Test("Ein Fehler nach einem Erfolg überdauert dessen Timer")
    func laterFailureSurvivesOldTimer() async throws {
        let monitor = makeMonitor()
        monitor.apply(event: "reloaded", file: "/w/A.swift", millis: 100, message: "")
        monitor.apply(event: "compile_failed", file: "/w/A.swift", millis: 0, message: "A.swift:3:1: error: x")
        try await Task.sleep(for: .milliseconds(300))
        #expect(monitor.status == .failed(file: "A.swift", message: "A.swift:3:1: error: x"))
    }

    @Test("Aufeinanderfolgende Erfolge behalten je ihren eigenen Ablauf")
    func consecutiveSuccessesEachExpire() async throws {
        let monitor = makeMonitor()
        monitor.successDisplayDuration = .milliseconds(200)
        monitor.apply(event: "reloaded", file: "/w/A.swift", millis: 100, message: "")
        try await Task.sleep(for: .milliseconds(120))
        monitor.apply(event: "reloaded", file: "/w/B.swift", millis: 100, message: "")
        // Der Timer des ersten Erfolgs wäre jetzt abgelaufen; der zweite Erfolg bleibt sichtbar.
        try await Task.sleep(for: .milliseconds(120))
        #expect(monitor.status == .reloaded(file: "B.swift", seconds: 0.1))
        try await Task.sleep(for: .milliseconds(300))
        #expect(monitor.status == nil)
    }

    @Test("Antippen löscht einen Fehler")
    func tapClearsFailure() {
        let monitor = makeMonitor()
        monitor.apply(event: "load_failed", file: "/w/A.swift", millis: 0, message: "neu bauen")
        monitor.clearStatus()
        #expect(monitor.status == nil)
    }
}
#endif
