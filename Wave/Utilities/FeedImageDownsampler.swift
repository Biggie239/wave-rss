import UIKit
import ImageIO

/// Downsamples remote images to the on-screen size before handing them to
/// SwiftUI, so feed scrolling doesn't trigger full-resolution decodes on the
/// main thread. Honours `URLCache.shared` via a standard `URLSession.data`
/// request so prefetched bytes are reused.
///
/// Distinct from `ImageDownsampler` (Wave/Services/), which is the pure
/// in-memory bytes-to-bytes downsample used by `AccountManager` for the
/// profile-photo write funnel. This one is the network-fetching async
/// variant feeding `RetryingAsyncImage` in the feed UI.
///
/// CPU-heavy ImageIO work runs via an explicit `@concurrent` boundary so it
/// leaves the main actor under `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`
/// and approachable concurrency.
enum FeedImageDownsampler {

    /// Fetch and downsample the image at `url` to at most `maxPixelSize`
    /// pixels on its longer edge. Returns `nil` on any failure (network,
    /// decode, non-image payload) — callers should treat that as the cue to
    /// show a placeholder / retry affordance.
    ///
    /// - Parameters:
    ///   - url: Remote image URL.
    ///   - maxPixelSize: Largest edge length in *device pixels* (not points).
    ///   - session: Override for tests. Defaults to the HTTPS-enforcing
    ///              session, which uses the app-wide `URLCache.shared`
    ///              configured at launch.
    ///
    /// Feeds still hand out `http://` image URLs (ESPN's `s.espncdn.com`).
    /// ATS blocks those, so the request goes out as HTTPS and redirects are
    /// kept on HTTPS too (B-046).
    static func thumbnail(
        for url: URL,
        maxPixelSize: CGFloat,
        session: URLSession = HTTPSEnforcingURLSession.shared
    ) async -> UIImage? {
        var request = URLRequest(url: FeedSubscriptionService.upgradedToHTTPS(url) ?? url)
        // Use revalidating cache so a previously-cached bad payload
        // (e.g. transient HTML error body served at an image URL) can
        // be refreshed once it expires upstream — `RetryingAsyncImage`'s
        // tap-to-retry stays effective rather than hitting the same
        // stale bytes forever (Codex P2 round 5, PR #7).
        request.cachePolicy = .useProtocolCachePolicy
        guard let (data, response) = try? await session.data(for: request) else {
            return nil
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            return nil
        }
        return await downsample(data: data, maxPixelSize: maxPixelSize)
    }

    /// Pure-data variant — exposed for tests and for callers that already have
    /// the bytes (e.g. cached payloads). Decodes off the caller's actor.
    static func downsample(data: Data, maxPixelSize: CGFloat) async -> UIImage? {
        if Task.isCancelled { return nil }
        guard let cgImage = await makeThumbnailCGImage(data: data, maxPixelSize: maxPixelSize) else {
            return nil
        }
        if Task.isCancelled { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// UIKit-free ImageIO core. Runs on the concurrent pool so JPEG/PNG decode
    /// and thumbnail generation do not occupy the main actor. Kept as a
    /// `CGImage?` return so a later shared core with `ImageDownsampler` stays
    /// trivial; `UIImage` wrapping happens after `await` on the caller.
    @concurrent
    private static func makeThumbnailCGImage(data: Data, maxPixelSize: CGFloat) async -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 1)
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
