import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

/// Memory-efficient image downsampling via ImageIO.
///
/// Avoids decoding the full-resolution image into a `UIImage`. Instead, ImageIO
/// reads only enough pixels to produce a thumbnail at the requested max
/// dimension, then re-encodes as JPEG. For profile photos this typically
/// shrinks 2–5 MB camera/library data to 30–80 KB — important because
/// `User.profileImageData` is stored on a SwiftData `@Model` and gets read
/// frequently from the main thread (HomeView avatar, ProfileView).
///
/// The function is pure and synchronous; call it off the main actor for big
/// inputs, or rely on the fact that ImageIO's thumbnail path is already very
/// fast (single-digit milliseconds for typical photos).
enum ImageDownsampler {
    /// Downsamples `data` so that the longest side is at most `maxPixelSize` px.
    /// Returns a JPEG-encoded `Data` blob. If the source is undecodable, the
    /// original `data` is returned unchanged so callers never lose the input.
    ///
    /// - Parameters:
    ///   - data: Source image bytes (any format ImageIO supports — HEIC, JPEG, PNG, …).
    ///   - maxPixelSize: Longest-side cap in **pixels**, not points. Default 512 covers
    ///     a 170pt circle at @3x, which is enough for every current avatar surface.
    ///   - compressionQuality: JPEG quality 0…1. 0.8 is the visually-lossless sweet spot.
    static func downsample(
        _ data: Data,
        maxPixelSize: Int = 512,
        compressionQuality: CGFloat = 0.8
    ) -> Data {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return data
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return data
        }
        let mutable = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutable,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return data
        }
        let destOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality
        ]
        CGImageDestinationAddImage(destination, thumb, destOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return data
        }
        return mutable as Data
    }
}
