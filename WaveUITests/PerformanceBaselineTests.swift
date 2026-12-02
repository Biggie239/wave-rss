import XCTest

/// Repeatable performance scenarios for the seeded corpus (`WAVE_PERF_SEED`).
/// Only meaningful on a physical device; run them with `scripts/perf-baseline.sh`.
final class PerformanceBaselineTests: XCTestCase {
    private let readerOpen = XCTOSSignpostMetric(subsystem: "wave.perf", category: "audit", name: "ReaderOpen")

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchedHomeList() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launch()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 20), "Home list did not appear")
        return (app, list)
    }

    private func manualOptions() -> XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStop]
        return options
    }

    /// The newest seeded article with a 100 KB body. Seeded as read, so it
    /// stays in the "All" filter while the reader marks articles read, and
    /// the same element comes back in every iteration and every run.
    private func stableArticle(in app: XCUIApplication) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label IN {'Alle', 'All', 'Todos', 'Tous'}")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 10), "All filter is missing")
        all.tap()

        let candidate = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Seed feed' AND label CONTAINS 'article 0'")).firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 10), "Seeded article is missing, run scripts/perf-baseline.sh")
        return app.buttons[candidate.label]
    }

    /// The reader's share button: present in every language this suite runs in.
    private func readerMarker(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN {'Teilen', 'Share', 'Compartir', 'Partager'}")).firstMatch
    }

    private func openTab(_ index: Int, in app: XCUIApplication) {
        let tab = app.tabBars.buttons.element(boundBy: index)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "Tab \(index) is missing")
        tab.tap()
    }

    /// Any card of a seeded article in the list on screen.
    private func anySeededArticle(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Seed feed'")).firstMatch
    }

    /// A feed outside the seeded folder, so it sits directly in the Feeds tab.
    /// The folder's own row reads "Seed Folder" and cannot match.
    private func seededFeedRow(in app: XCUIApplication) -> XCUIElement {
        openTab(1, in: app)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Seed Feed'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Seeded feed is missing")
        return row
    }

    /// The folder's "All" row: every article of 15 feeds, 3000 in total.
    private func seededFolderAllRow(in app: XCUIApplication) -> XCUIElement {
        openTab(1, in: app)
        let folder = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Seed Folder'")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10), "Seeded folder is missing, run scripts/perf-baseline.sh")
        folder.tap()
        let all = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH 'Alle' OR label BEGINSWITH 'All' OR label BEGINSWITH 'Todos' OR label BEGINSWITH 'Tous'"
        )).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 10), "Folder All row is missing")
        return all
    }

    private func measureListOpen(row: XCUIElement, in app: XCUIApplication) {
        measure(metrics: [XCTClockMetric()], options: manualOptions()) {
            row.tap()
            XCTAssertTrue(anySeededArticle(in: app).waitForExistence(timeout: 20), "List did not open")
            stopMeasuring()
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(row.waitForExistence(timeout: 10), "Did not return from the list")
            sleep(1)
        }
    }

    private func measureScrolling(_ list: XCUIElement) {
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: manualOptions()) {
            for _ in 0..<8 {
                list.swipeUp(velocity: .fast)
            }
            stopMeasuring()
            for _ in 0..<8 {
                list.swipeDown(velocity: .fast)
            }
        }
    }

    func testColdLaunch() {
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)]) {
            XCUIApplication().launch()
        }
    }

    func testHomeScrolling() {
        let (_, list) = launchedHomeList()
        measureScrolling(list)
    }

    func testFeedListOpen() {
        let (app, _) = launchedHomeList()
        measureListOpen(row: seededFeedRow(in: app), in: app)
    }

    func testFeedListScrolling() {
        let (app, _) = launchedHomeList()
        seededFeedRow(in: app).tap()
        XCTAssertTrue(anySeededArticle(in: app).waitForExistence(timeout: 20), "List did not open")
        measureScrolling(app.collectionViews.firstMatch)
    }

    func testFolderListOpen() {
        let (app, _) = launchedHomeList()
        measureListOpen(row: seededFolderAllRow(in: app), in: app)
    }

    func testFolderListScrolling() {
        let (app, _) = launchedHomeList()
        seededFolderAllRow(in: app).tap()
        XCTAssertTrue(anySeededArticle(in: app).waitForExistence(timeout: 20), "List did not open")
        measureScrolling(app.collectionViews.firstMatch)
    }

    func testSavedScrolling() {
        let (app, _) = launchedHomeList()
        openTab(2, in: app)
        XCTAssertTrue(anySeededArticle(in: app).waitForExistence(timeout: 20), "Saved list did not open")
        measureScrolling(app.scrollViews.firstMatch)
    }

    func testReaderOpen() {
        let (app, _) = launchedHomeList()
        let article = stableArticle(in: app)

        measure(metrics: [readerOpen], options: manualOptions()) {
            article.tap()
            XCTAssertTrue(readerMarker(in: app).waitForExistence(timeout: 10), "Reader did not open")
            stopMeasuring()
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(article.waitForExistence(timeout: 10), "Did not return to Home")
            sleep(1)
        }
    }

    func testReaderScrolling() {
        let (app, _) = launchedHomeList()
        stableArticle(in: app).tap()
        XCTAssertTrue(readerMarker(in: app).waitForExistence(timeout: 10), "Reader did not open")
        let reader = app.scrollViews.firstMatch

        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: manualOptions()) {
            for _ in 0..<6 {
                reader.swipeUp(velocity: .fast)
            }
            stopMeasuring()
            for _ in 0..<6 {
                reader.swipeDown(velocity: .fast)
            }
        }
    }
}
