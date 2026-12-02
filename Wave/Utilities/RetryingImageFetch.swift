import UIKit

/// Cancellation-aware fetch loop shared by `RetryingAsyncImage`.
///
/// Extracted so superseded / cancelled loads can be regression-tested
/// without standing up a full SwiftUI view hierarchy. The view still
/// owns `@State`; this type only decides the outcome that may be applied.
nonisolated enum RetryingImageFetch: Sendable {

    enum Outcome: Sendable, Equatable {
        case image(UIImage)
        case failed
        case cancelled

        static func == (lhs: Outcome, rhs: Outcome) -> Bool {
            switch (lhs, rhs) {
            case (.failed, .failed), (.cancelled, .cancelled):
                return true
            case (.image(let a), .image(let b)):
                return a === b
            default:
                return false
            }
        }
    }

    typealias ThumbnailLoader = @Sendable (URL, CGFloat) async -> UIImage?

    static let defaultMaxRetries = 3
    static let defaultRetryDelays: [UInt64] = [1_000_000_000, 2_000_000_000, 3_000_000_000]

    static func fetch(
        url: URL,
        pixelTarget: CGFloat,
        maxRetries: Int = defaultMaxRetries,
        retryDelays: [UInt64] = defaultRetryDelays,
        loadThumbnail: ThumbnailLoader,
        onRetryScheduled: (@MainActor () -> Void)? = nil
    ) async -> Outcome {
        var attempt = 0
        while true {
            if let loaded = await loadThumbnail(url, pixelTarget) {
                // Bail before the caller writes view state so a cancelled
                // or superseded decode cannot paint a reused card.
                if Task.isCancelled { return .cancelled }
                return .image(loaded)
            }
            if Task.isCancelled { return .cancelled }
            if attempt >= maxRetries {
                return .failed
            }
            let delay = retryDelays[min(attempt, retryDelays.count - 1)]
            if let onRetryScheduled {
                await onRetryScheduled()
            }
            try? await Task.sleep(nanoseconds: delay)
            if Task.isCancelled { return .cancelled }
            attempt += 1
        }
    }
}
