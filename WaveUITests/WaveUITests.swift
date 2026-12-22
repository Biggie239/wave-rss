//
//  WaveUITests.swift
//  WaveUITests
//
//  Created on 22.01.26.
//

import Foundation
import Testing
import XCUIAutomation

/// UI-Tests in Swift Testing. Alle Suiten hängen unter dieser einen und laufen
/// nacheinander, weil sie dieselbe App steuern. Swift Testing beendet die App nach
/// einem Test nicht von selbst wie XCTest; jeder Test beendet sie deshalb selbst,
/// sonst scheitert der nächste Start. Messläufe (`measure {}`) bleiben XCTest,
/// siehe `LaunchPerformanceTests` und `PerformanceBaselineTests`.
@MainActor
@Suite(.serialized)
struct WaveUITests {
    /// App-Seite gepinnt in `UITestLaunchOptionsTests.argumentNameMatchesUITests`;
    /// diese Seite sichert `appLaunchesToStart` ab (ohne Skip keine Startseite).
    static let skipOnboardingArgument = "WAVE_UITEST_SKIP_ONBOARDING"
    static let inMemoryStoreArgument = "WAVE_UITEST_IN_MEMORY"
    /// App-Seite gepinnt in `DemoSeederTests.launchArgumentsMatchUITests`.
    static let demoSeedArgument = "WAVE_DEMO_SEED"

    /// Layoutunabhängige Anker in der App (iPhone, iPad, iPhone Duo, iOS 18.6+).
    static let homeRootIdentifier = "home.root"
    static let readerRootIdentifier = "reader.root"
    static let searchRootIdentifier = "search.root"
    static let searchResultsListIdentifier = "search.resultsList"
    static let dailyDigestButtonIdentifier = "home.dailyDigestButton"
    static let dailyDigestPageIdentifier = "dailyDigest.page"
    static let dailyDigestCloseButtonIdentifier = "dailyDigest.closeButton"

    /// Deterministischer Artikel aus `DemoSeedContent` (ungelesen, < 24h alt).
    static let demoArticleTitle = "Hafenfest zieht 40.000 Gäste an"
    static let demoSearchQuery = "Hafenfest"

    static let firstScreenTimeout: TimeInterval = 20
    static let stepTimeout: TimeInterval = 15

    /// Die App startet und zeigt die Startseite, auch auf einem frischen
    /// Simulator: Der Startparameter schließt das Onboarding als Gast ab.
    @Test func appLaunchesToStart() throws {
        let app = try Self.launchToStart()
        app.terminate()
    }

    /// Öffnet einen Demo-Artikel von der Startseite im Reader und prüft,
    /// dass der Reader erscheint und den erwarteten Artikeltitel zeigt.
    @Test func openArticleFromHomeInReader() throws {
        let app = try Self.launchToStart(withDemoData: true)
        defer { app.terminate() }

        let homeList = app.descendants(matching: .any)[Self.homeRootIdentifier]
        let articleElement = Self.articleButton(titled: Self.demoArticleTitle, in: homeList)
        try #require(
            Self.waitForElement(articleElement, scrolling: homeList),
            "Demo-Artikel '\(Self.demoArticleTitle)' erschien nicht auf der Startseite"
        )
        articleElement.tap()

        try Self.requireReaderShowing(title: Self.demoArticleTitle, in: app)
    }

    /// Öffnet die Suche, sucht nach einem Demo-Artikel, wählt den Treffer
    /// innerhalb der Ergebnisliste und prüft den erwarteten Artikel im Reader.
    @Test func searchFindsDemoArticleAndOpensReader() throws {
        let app = try Self.launchToStart(withDemoData: true)
        defer { app.terminate() }

        let searchTab = app.tabBars.buttons.matching(
            NSPredicate(format: "label IN {'Suche', 'Search', 'Buscar', 'Rechercher'}")
        ).firstMatch
        try #require(searchTab.waitForExistence(timeout: Self.stepTimeout), "Suche-Tab erschien nicht")
        searchTab.tap()

        let searchField = app.searchFields.firstMatch
        try #require(searchField.waitForExistence(timeout: Self.stepTimeout), "Suchfeld erschien nicht")
        searchField.tap()
        searchField.typeText(Self.demoSearchQuery)

        let resultsList = app.descendants(matching: .any)[Self.searchResultsListIdentifier]
        try #require(resultsList.waitForExistence(timeout: Self.stepTimeout), "Suchergebnisse erschienen nicht")

        let hit = Self.articleButton(titled: Self.demoArticleTitle, in: resultsList)
        try #require(hit.waitForExistence(timeout: Self.stepTimeout), "Suchtreffer '\(Self.demoArticleTitle)' erschien nicht in der Ergebnisliste")
        hit.tap()

        try Self.requireReaderShowing(title: Self.demoArticleTitle, in: app)
    }

    /// Öffnet den Daily Digest („Der Tag“) über den Start-Button, prüft die
    /// gefüllte Ausgabe, schließt ihn und prüft, dass der Digest verschwindet.
    @Test func dailyDigestOpensWithEditionAndCloses() throws {
        let app = try Self.launchToStart(withDemoData: true)
        defer { app.terminate() }

        let digestButton = app.buttons[Self.dailyDigestButtonIdentifier]
        try #require(digestButton.waitForExistence(timeout: Self.stepTimeout), "Daily-Digest-Button erschien nicht")
        digestButton.tap()

        let digestPage = app.descendants(matching: .any)[Self.dailyDigestPageIdentifier]
        try #require(digestPage.waitForExistence(timeout: Self.stepTimeout), "Daily-Digest-Ausgabe erschien nicht")

        let closeButton = app.buttons[Self.dailyDigestCloseButtonIdentifier]
        try #require(closeButton.waitForExistence(timeout: Self.stepTimeout), "Schließen-Button im Daily Digest erschien nicht")
        closeButton.tap()

        #expect(digestPage.waitForNonExistence(timeout: Self.stepTimeout), "Daily-Digest-Ausgabe verschwand nach Schließen nicht")
        let home = app.descendants(matching: .any)[Self.homeRootIdentifier]
        #expect(home.waitForExistence(timeout: Self.stepTimeout), "Startseite erschien nach Schließen des Daily Digest nicht")
    }

    // MARK: - Shared Step Helpers

    /// Startet Wave mit isoliertem In-Memory-Store, definierten Prozess-Einstellungen
    /// (`NSArgumentDomain`, ohne Disk-Schreibzugriff) und übersprungenem Onboarding.
    /// Bricht den Test ab, wenn die App nicht startet oder die Startseite ausbleibt,
    /// und beendet die App vorher selbst.
    static func launchToStart(withDemoData: Bool = false) throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments.append(contentsOf: [
            inMemoryStoreArgument,
            skipOnboardingArgument,
            "-useICloudSync", "NO",
            "-homeSortOrder", "newest",
            "-dailyDigestSource", "all"
        ])
        if withDemoData {
            app.launchArguments.append(demoSeedArgument)
        }
        app.launch()
        let reachedStart = app.wait(for: .runningForeground, timeout: 10)
            && app.descendants(matching: .any)[homeRootIdentifier].waitForExistence(timeout: firstScreenTimeout)
        if !reachedStart { app.terminate() }
        try #require(reachedStart, "Startseite (\(homeRootIdentifier)) erschien nicht")
        return app
    }

    /// Prüft, dass der Reader (`reader.root`) offen ist und den erwarteten Artikeltitel darin zeigt.
    private static func requireReaderShowing(title: String, in app: XCUIApplication) throws {
        let reader = app.descendants(matching: .any)[readerRootIdentifier]
        try #require(reader.waitForExistence(timeout: stepTimeout), "Reader (\(readerRootIdentifier)) erschien nicht")
        #expect(
            reader.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
                .waitForExistence(timeout: stepTimeout),
            "Erwarteter Artikeltitel '\(title)' erschien nicht im Reader"
        )
    }

    /// Findet eine Artikelzeile innerhalb eines Containers anhand ihres Titels.
    private static func articleButton(titled title: String, in container: XCUIElement) -> XCUIElement {
        container.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    /// Wartet auf ein anklickbares Element in einer Lazy-Liste und scrollt bei Bedarf
    /// langsam (ohne Nachlauf) bis zu `maxSwipes`-mal nach unten.
    ///
    /// Die Wartezeiten je Schritt sind bewusst kurz: Xcode 27.3 bricht jeden UI-Test
    /// nach dem ersten einer Sitzung ab, sobald er 30 Sekunden läuft. Er läuft
    /// verschachtelt in der Wartezeit auf das Ende der vorigen Bildschirmaufnahme
    /// („requesting to stop screen recording“), und deren Ablauf unterbricht ihn.
    private static func waitForElement(
        _ element: XCUIElement,
        scrolling container: XCUIElement,
        maxSwipes: Int = 5
    ) -> Bool {
        // Erst laden lassen; danach steht eine fehlende Zeile nur weiter unten.
        guard container.buttons.firstMatch.waitForExistence(timeout: 5) else { return false }
        if element.waitForExistence(timeout: 1), element.isHittable { return true }
        for _ in 0..<maxSwipes {
            container.swipeUp(velocity: .slow)
            if element.waitForExistence(timeout: 1), element.isHittable { return true }
        }
        return false
    }
}
