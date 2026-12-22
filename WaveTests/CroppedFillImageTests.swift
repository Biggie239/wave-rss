import SwiftUI
import Testing
import UIKit
@testable import Wave

/// Article cards must crop images to their frame, never stretch them.
@MainActor
struct CroppedFillImageTests {
    private static let frame = CGSize(width: 360, height: 180)

    @Test("A centred square stays square and the frame is kept", arguments: [
        CGSize(width: 600, height: 600),   // square
        CGSize(width: 600, height: 900),   // portrait
        CGSize(width: 800, height: 600),   // 4:3
        CGSize(width: 1600, height: 900),  // 16:9
        CGSize(width: 1800, height: 600),  // very wide
    ])
    func keepsProportions(imageSize: CGSize) throws {
        let view = CroppedFillImage(image: Image(uiImage: Self.imageWithCentredSquare(size: imageSize)))
            .frame(height: Self.frame.height)
            .frame(width: Self.frame.width)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        let rendered = try #require(renderer.cgImage)

        #expect(rendered.width == Int(Self.frame.width))
        #expect(rendered.height == Int(Self.frame.height))

        let square = try Self.redBounds(in: rendered)
        #expect(square.width > 0)
        #expect(abs(square.width - square.height) <= 2, "Square became \(square.width) × \(square.height)")
    }

    /// Blue image with a red square in the middle, small enough to survive every crop.
    private static func imageWithCentredSquare(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.red.setFill()
            context.fill(CGRect(x: size.width / 2 - 75, y: size.height / 2 - 75, width: 150, height: 150))
        }
    }

    private static func redBounds(in image: CGImage) throws -> CGRect {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var bounds = CGRect.null
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                if pixels[index] > 128, pixels[index + 2] < 128 {
                    bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return bounds
    }
}
