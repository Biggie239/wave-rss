//
//  WaveUITestsLaunchTests.swift
//  WaveUITests
//
//  Created on 22.01.26.
//

import Testing
import UIKit
import XCUIAutomation

extension WaveUITests {

    /// Startseite als Anhang, aufgenommen, sobald die Startseite steht.
    @MainActor
    @Suite struct LaunchTests {

        @Test func launchScreen() throws {
            let app = try WaveUITests.launchToStart()
            defer { app.terminate() }

            Attachment.record(app.screenshot().image, named: "Launch Screen")
        }
    }
}
