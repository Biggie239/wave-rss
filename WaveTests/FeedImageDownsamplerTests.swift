import Testing
import Foundation
import ImageIO
import UniformTypeIdentifiers
import UIKit
@testable import Wave

/// Behavioural coverage for the feed card image pipeline.
/// Performance (main-actor isolation) is verified via Instruments on device,
/// not by wall-clock assertions here.
struct FeedImageDownsamplerTests {

    // MARK: - Fixtures

    private func pngData(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: width, height: height),
            format: format
        )
        let image = renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard let data = image.pngData() else {
            Issue.record("Failed to encode PNG fixture")
            return Data()
        }
        return data
    }

    /// Landscape JPEG with EXIF orientation `.right` (rotate 90° CW).
    /// After honouring the transform, the decoded thumbnail is portrait.
    private func orientedJPEGData() throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: 400, height: 200),
            format: format
        )
        let image = renderer.image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        }
        guard let cgImage = image.cgImage else {
            try Test.cancel("Unable to create CGImage for orientation fixture")
        }

        let mutable = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutable,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            try Test.cancel("Unable to create JPEG destination")
        }
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue
        ]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try Test.cancel("Unable to finalize oriented JPEG")
        }
        return mutable as Data
    }

    private func makeSession(
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> URLSession {
        StubURLProtocol.makeSession(handler: handler)
    }

    // MARK: - downsample

    @Test func downsampleCapsLongestEdge() async {
        let data = pngData(width: 2000, height: 1000)
        let image = await FeedImageDownsampler.downsample(data: data, maxPixelSize: 400)
        guard let image else {
            Issue.record("Expected a downsampled image")
            return
        }
        let longest = max(image.size.width * image.scale, image.size.height * image.scale)
        #expect(longest <= 401)
    }

    @Test func downsampleHonoursOrientationTransform() async throws {
        let data = try orientedJPEGData()
        let image = await FeedImageDownsampler.downsample(data: data, maxPixelSize: 200)
        guard let image else {
            Issue.record("Expected oriented thumbnail")
            return
        }
        // Source pixels are 400×200 with orientation `.right` → display size 200×400.
        // Capped at 200 on the long edge → 100×200.
        #expect(image.size.height > image.size.width)
        let longest = max(image.size.width * image.scale, image.size.height * image.scale)
        #expect(longest <= 201)
    }

    @Test func downsampleReturnsNilForInvalidData() async {
        let image = await FeedImageDownsampler.downsample(
            data: Data("not-an-image".utf8),
            maxPixelSize: 100
        )
        #expect(image == nil)
    }

    @Test func downsampleClampsNonPositivePixelSize() async {
        let data = pngData(width: 64, height: 64)
        let image = await FeedImageDownsampler.downsample(data: data, maxPixelSize: 0)
        guard let image else {
            Issue.record("Expected clamp-to-1px thumbnail")
            return
        }
        let longest = max(image.size.width * image.scale, image.size.height * image.scale)
        #expect(longest <= 1.5)
    }

    @Test func downsampleReturnsNilWhenTaskCancelledBeforeDecode() async {
        let data = pngData(width: 256, height: 256)
        let task = Task {
            await FeedImageDownsampler.downsample(data: data, maxPixelSize: 100)
        }
        task.cancel()
        let image = await task.value
        #expect(image == nil)
    }

    // MARK: - thumbnail(for:session:)

    @Test func thumbnailReturnsNilForNonSuccessHTTPStatusWithoutDecoding() async {
        let requestFlag = RequestFlag()
        let session = makeSession { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)
            )
            // Deliberately invalid image bytes — status gate must return before
            // decode. Stub hit proves the network path ran.
            requestFlag.mark()
            return (response, Data("not-an-image".utf8))
        }
        defer { session.invalidateAndCancel() }

        let url = URL(string: "https://example.com/missing.jpg")!
        let image = await FeedImageDownsampler.thumbnail(
            for: url,
            maxPixelSize: 100,
            session: session
        )
        #expect(image == nil)
        #expect(requestFlag.wasHit)
    }

    @Test func thumbnailReturnsDownsampledImageForSuccess() async {
        let png = pngData(width: 800, height: 600)
        let session = makeSession { request in
            let url = try #require(request.url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
                    "Content-Type": "image/png"
                ])
            )
            return (response, png)
        }
        defer { session.invalidateAndCancel() }

        let url = URL(string: "https://example.com/photo.png")!
        let image = await FeedImageDownsampler.thumbnail(
            for: url,
            maxPixelSize: 200,
            session: session
        )
        guard let image else {
            Issue.record("Expected successful thumbnail")
            return
        }
        let longest = max(image.size.width * image.scale, image.size.height * image.scale)
        #expect(longest <= 201)
    }

    /// B-046: ESPN hands out `http://` image URLs, which ATS blocks.
    @Test func thumbnailRequestsInsecureImageURLsOverHTTPS() async {
        let png = pngData(width: 80, height: 60)
        let requested = RequestedURL()
        let session = makeSession { request in
            let url = try #require(request.url)
            requested.set(url)
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
                    "Content-Type": "image/png"
                ])
            )
            return (response, png)
        }
        defer { session.invalidateAndCancel() }

        let url = URL(string: "http://s.espncdn.com/stitcher/events/1.png?templateId=espn.com.share.1")!
        let image = await FeedImageDownsampler.thumbnail(for: url, maxPixelSize: 200, session: session)

        #expect(image != nil)
        #expect(
            requested.value?.absoluteString
                == "https://s.espncdn.com/stitcher/events/1.png?templateId=espn.com.share.1"
        )
    }
}

// MARK: - Helpers

private final class RequestedURL: @unchecked Sendable {
    private let lock = NSLock()
    private var url: URL?

    var value: URL? {
        lock.lock()
        defer { lock.unlock() }
        return url
    }

    func set(_ newValue: URL) {
        lock.lock()
        defer { lock.unlock() }
        url = newValue
    }
}

private final class RequestFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var hit = false

    var wasHit: Bool {
        lock.lock()
        defer { lock.unlock() }
        return hit
    }

    func mark() {
        lock.lock()
        hit = true
        lock.unlock()
    }
}
