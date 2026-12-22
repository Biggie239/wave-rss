//
//  LaunchPerformanceTests.swift
//  WaveUITests
//
//  Created on 15.12.26.
//

import XCTest

/// Startzeit-Messung bis zur Startseite (fester Zustand über `WAVE_UITEST_SKIP_ONBOARDING`,
/// unabhängig vom vorherigen Simulatorzustand). Bleibt XCTest, weil Swift Testing kein `measure {}` hat.
final class LaunchPerformanceTests: XCTestCase {

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments.append(WaveUITests.skipOnboardingArgument)
            app.launch()
        }
    }
}
