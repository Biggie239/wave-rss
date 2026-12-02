import Testing
import Foundation
import UIKit
@testable import Wave

struct RetryingImageFetchTests {

    private func solidImage(color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format)
            .image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            }
    }

    @Test func supersededLoadReturnsCancelledAndDoesNotWin() async {
        let urlA = URL(string: "https://example.com/a.png")!
        let urlB = URL(string: "https://example.com/b.png")!
        let imageA = solidImage(color: .red)
        let imageB = solidImage(color: .blue)
        let gate = AsyncGate()

        let loader: RetryingImageFetch.ThumbnailLoader = { url, _ in
            if url == urlA {
                await gate.wait()
                return imageA
            }
            return imageB
        }

        let taskA = Task {
            await RetryingImageFetch.fetch(
                url: urlA,
                pixelTarget: 100,
                maxRetries: 0,
                loadThumbnail: loader
            )
        }

        // Let task A reach the gate before B completes.
        try? await Task.sleep(nanoseconds: 20_000_000)

        let resultB = await RetryingImageFetch.fetch(
            url: urlB,
            pixelTarget: 100,
            maxRetries: 0,
            loadThumbnail: loader
        )
        taskA.cancel()
        await gate.release()
        let resultA = await taskA.value

        guard case .image(let loadedB) = resultB else {
            Issue.record("Expected B to succeed")
            return
        }
        #expect(loadedB === imageB)
        #expect(resultA == .cancelled)
    }

    @Test func retriesThenSucceedsAfterTransientFailures() async {
        let url = URL(string: "https://example.com/retry.png")!
        let success = solidImage(color: .green)
        let counter = AttemptCounter()

        let loader: RetryingImageFetch.ThumbnailLoader = { _, _ in
            let attempt = await counter.next()
            if attempt < 2 { return nil }
            return success
        }

        let outcome = await RetryingImageFetch.fetch(
            url: url,
            pixelTarget: 100,
            maxRetries: 3,
            retryDelays: [1_000_000, 1_000_000, 1_000_000],
            loadThumbnail: loader
        )

        guard case .image(let image) = outcome else {
            Issue.record("Expected success after retries")
            return
        }
        #expect(image === success)
        let attempts = await counter.value
        #expect(attempts == 3)
    }

    @Test func exhaustedRetriesReturnFailed() async {
        let url = URL(string: "https://example.com/gone.png")!
        let outcome = await RetryingImageFetch.fetch(
            url: url,
            pixelTarget: 100,
            maxRetries: 2,
            retryDelays: [1_000_000, 1_000_000],
            loadThumbnail: { _, _ in nil }
        )
        #expect(outcome == .failed)
    }
}

// MARK: - Test helpers

private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }
}

private actor AttemptCounter {
    private(set) var value = 0

    func next() -> Int {
        let current = value
        value += 1
        return current
    }
}
