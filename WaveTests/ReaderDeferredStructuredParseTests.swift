import Testing
import Foundation
@testable import Wave

private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false

    func open() {
        lock.lock()
        opened = true
        lock.unlock()
    }

    var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return opened
    }
}

/// Counts parse bodies that are inside their work at the same time.
private final class BodyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var maximum = 0

    func enter() {
        lock.withLock {
            active += 1
            maximum = max(maximum, active)
        }
    }

    func leave() { lock.withLock { active -= 1 } }
    var peak: Int { lock.withLock { maximum } }
}

private func waitUntil(_ predicate: @escaping @Sendable () -> Bool, timeout: Duration = .seconds(2)) async {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if predicate() {
            return
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Timed out waiting for condition")
}

private func waitForAcceptedRequests(_ count: Int, on flight: ReaderStructuredParseFlight) async {
    let deadline = ContinuousClock.now + .seconds(2)
    while ContinuousClock.now < deadline {
        if await flight.acceptedRequests >= count { return }
        try? await Task.sleep(for: .milliseconds(1))
    }
    Issue.record("Timed out waiting for \(count) accepted requests")
}

struct ReaderDeferredStructuredParseTests {
    @Test func shouldPublishRequiresMatchingArticleAndNoCancellation() {
        let id = UUID()
        #expect(
            ReaderDeferredStructuredParse.shouldPublish(
                expectedArticleID: id,
                currentArticleID: id,
                isCancelled: false
            )
        )
        #expect(
            !ReaderDeferredStructuredParse.shouldPublish(
                expectedArticleID: id,
                currentArticleID: id,
                isCancelled: true
            )
        )
        #expect(
            !ReaderDeferredStructuredParse.shouldPublish(
                expectedArticleID: id,
                currentArticleID: UUID(),
                isCancelled: false
            )
        )
    }

    @MainActor
    @Test func cancelBeforeParseFinishesDoesNotPublish() async {
        let expectedID = UUID()
        var published: [ContentBlock]?
        let flight = ReaderStructuredParseFlight()
        let proceed = DispatchSemaphore(value: 0)
        let entered = Gate()

        let task = ReaderDeferredStructuredParse.schedule(
            html: "<p>large</p>",
            expectedArticleID: expectedID,
            currentArticleID: { expectedID },
            flight: flight,
            parse: { _ in
                entered.open()
                proceed.wait()
                return [.paragraph(AttributedString("should-not-publish"))]
            },
            publish: { blocks in
                published = blocks
            }
        )

        await waitUntil { entered.isOpen }
        task.cancel()
        await flight.invalidate()
        proceed.signal()

        try? await Task.sleep(for: .milliseconds(100))
        #expect(published == nil)
    }

    @MainActor
    @Test func successfulParsePublishesWhenStillActive() async {
        let expectedID = UUID()
        var published: [ContentBlock]?
        let publishedGate = Gate()
        let flight = ReaderStructuredParseFlight()

        _ = ReaderDeferredStructuredParse.schedule(
            html: "<p>ok</p>",
            expectedArticleID: expectedID,
            currentArticleID: { expectedID },
            flight: flight,
            parse: { _ in [.paragraph(AttributedString("ok"))] },
            publish: { blocks in
                published = blocks
                publishedGate.open()
            }
        )

        await waitUntil { publishedGate.isOpen }
        #expect(published?.count == 1)
    }

    @MainActor
    @Test func rescheduleDoesNotPublishSupersededResult() async {
        let firstID = UUID()
        let secondID = UUID()
        var publishedFor: UUID?
        let flight = ReaderStructuredParseFlight()
        let firstProceed = DispatchSemaphore(value: 0)
        let firstEntered = Gate()
        let secondDone = Gate()

        let firstTask = ReaderDeferredStructuredParse.schedule(
            html: "<p>first</p>",
            expectedArticleID: firstID,
            currentArticleID: { firstID },
            flight: flight,
            parse: { _ in
                firstEntered.open()
                firstProceed.wait()
                return [.paragraph(AttributedString("first"))]
            },
            publish: { _ in
                publishedFor = firstID
            }
        )

        await waitUntil { firstEntered.isOpen }

        firstTask.cancel()
        _ = ReaderDeferredStructuredParse.schedule(
            html: "<p>second</p>",
            expectedArticleID: secondID,
            currentArticleID: { secondID },
            flight: flight,
            parse: { _ in [.paragraph(AttributedString("second"))] },
            publish: { _ in
                publishedFor = secondID
                secondDone.open()
            }
        )

        firstProceed.signal()
        await waitUntil { secondDone.isOpen }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(publishedFor == secondID)
    }

    @Test func singleFlightBoundsConcurrentParses() async {
        let flight = ReaderStructuredParseFlight()
        await flight.resetDiagnostics()

        let firstProceed = DispatchSemaphore(value: 0)
        let firstEntered = Gate()
        let secondEntered = Gate()

        async let first: [ContentBlock]? = flight.run(html: "a") { _ in
            firstEntered.open()
            firstProceed.wait()
            return [.paragraph(AttributedString("a"))]
        }

        await waitUntil { firstEntered.isOpen }

        let secondTask = Task {
            await flight.run(html: "b") { _ in
                secondEntered.open()
                return [.paragraph(AttributedString("b"))]
            }
        }

        try? await Task.sleep(for: .milliseconds(100))
        let peakWhileFirstRunning = await flight.peakConcurrentParses
        #expect(peakWhileFirstRunning == 1)

        firstProceed.signal()
        _ = await first
        let secondResult = await secondTask.value
        await waitUntil { secondEntered.isOpen }

        let peak = await flight.peakConcurrentParses
        #expect(peak == 1)
        #expect(secondResult?.count == 1)
    }

    /// B-038: when a parse finished, its own `run` and the waiting `run`
    /// both resumed in no fixed order. If the waiter went first, the
    /// finished one wiped the waiter's in-flight handle, and a third request
    /// then started while the waiter's parse was still running.
    ///
    /// The order of the three requests is fixed by acknowledgements, not by
    /// sleeps: each `run` is confirmed as queued before the next step, and
    /// the waiter's parse is held open while the third request arrives.
    /// Overlap is measured in the parse bodies, not by the flight's counter.
    /// Only the resume order inside the flight is left to the scheduler,
    /// hence the repetitions.
    @Test func laterRequestNeverOverlapsAParseStillRunning() async {
        let bodies = BodyCounter()

        for _ in 0..<100 {
            let flight = ReaderStructuredParseFlight()
            let firstProceed = DispatchSemaphore(value: 0)
            let waiterProceed = DispatchSemaphore(value: 0)
            let firstEntered = Gate()
            let waiterEntered = Gate()
            let parse: @Sendable (String) -> [ContentBlock] = { html in
                bodies.enter()
                switch html {
                case "first":
                    firstEntered.open()
                    firstProceed.wait()
                case "waiter":
                    waiterEntered.open()
                    waiterProceed.wait()
                default:
                    break
                }
                bodies.leave()
                return [.paragraph(AttributedString(html))]
            }

            let first = Task { await flight.run(html: "first", parse: parse) }
            await waitUntil { firstEntered.isOpen }

            let waiter = Task { await flight.run(html: "waiter", parse: parse) }
            await waitForAcceptedRequests(2, on: flight)

            firstProceed.signal()
            let firstResult = await first.value
            await waitUntil { waiterEntered.isOpen }

            let third = Task { await flight.run(html: "third", parse: parse) }
            await waitForAcceptedRequests(3, on: flight)
            // Room for a wrongly unblocked third parse to enter its body.
            try? await Task.sleep(for: .milliseconds(2))

            waiterProceed.signal()
            let waiterResult = await waiter.value
            let thirdResult = await third.value

            #expect(firstResult == nil)
            #expect(waiterResult == nil)
            #expect(thirdResult?.count == 1)
        }

        #expect(bodies.peak == 1)
    }

    @Test func invalidateWhileWaitingSkipsSupersededParse() async {
        let flight = ReaderStructuredParseFlight()
        let firstProceed = DispatchSemaphore(value: 0)
        let firstEntered = Gate()

        async let first: [ContentBlock]? = flight.run(html: "a") { _ in
            firstEntered.open()
            firstProceed.wait()
            return [.paragraph(AttributedString("a"))]
        }

        await waitUntil { firstEntered.isOpen }

        let secondTask = Task {
            await flight.run(html: "b") { _ in
                [.paragraph(AttributedString("b"))]
            }
        }

        try? await Task.sleep(for: .milliseconds(30))
        await flight.invalidate()
        firstProceed.signal()

        let firstResult = await first
        let secondResult = await secondTask.value

        #expect(firstResult == nil)
        #expect(secondResult == nil)
    }

    @MainActor
    @Test func dismissingOneReaderFlightDoesNotCancelSiblingReader() async {
        let flightA = ReaderStructuredParseFlight()
        let flightB = ReaderStructuredParseFlight()
        let idA = UUID()
        let idB = UUID()

        var publishedA: [ContentBlock]?
        var publishedB: [ContentBlock]?
        let aEntered = Gate()
        let bPublished = Gate()
        let aProceed = DispatchSemaphore(value: 0)

        let taskA = ReaderDeferredStructuredParse.schedule(
            html: "<p>A</p>",
            expectedArticleID: idA,
            currentArticleID: { idA },
            flight: flightA,
            parse: { _ in
                aEntered.open()
                aProceed.wait()
                return [.paragraph(AttributedString("A"))]
            },
            publish: { blocks in
                publishedA = blocks
            }
        )

        await waitUntil { aEntered.isOpen }

        _ = ReaderDeferredStructuredParse.schedule(
            html: "<p>B</p>",
            expectedArticleID: idB,
            currentArticleID: { idB },
            flight: flightB,
            parse: { _ in [.paragraph(AttributedString("B"))] },
            publish: { blocks in
                publishedB = blocks
                bPublished.open()
            }
        )

        taskA.cancel()
        await flightA.invalidate()
        aProceed.signal()

        await waitUntil { bPublished.isOpen }
        try? await Task.sleep(for: .milliseconds(50))

        #expect(publishedA == nil)
        #expect(publishedB?.count == 1)
    }
}
