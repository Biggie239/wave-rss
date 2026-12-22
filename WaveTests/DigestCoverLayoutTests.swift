import SwiftUI
import Testing
import UIKit
@testable import Wave

/// The digest cover runs edge to edge, also where the system reserves a side
/// bar (iPhone Duo) or side margins (iPhone in landscape).
@MainActor
struct DigestCoverLayoutTests {
    private static let size = CGSize(width: 800, height: 600)

    @Test("The photo area reaches both screen edges", arguments: [
        UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 84),
        UIEdgeInsets(top: 0, left: 62, bottom: 0, right: 62),
        UIEdgeInsets.zero,
    ])
    func coverFillsTheWidth(insets: UIEdgeInsets) throws {
        let image = try render(insets: insets)

        // Control: the white page below the cover proves something was drawn.
        #expect(try brightness(of: image, x: Int(Self.size.width) / 2, y: 590) > 0.9)

        // Upper half: photo only. Near the bottom: text scrim on top of it.
        for y in [150, 480] {
            for x in [2, Int(Self.size.width) - 3] {
                let brightness = try brightness(of: image, x: x, y: y)
                #expect(brightness < 0.5, "Page background shows at x \(x), y \(y)")
            }
        }
    }

    /// Cover without an image URL: its dark base colour stands in for the photo.
    private func render(insets: UIEdgeInsets) throws -> CGImage {
        let article = Article(
            guid: "cover",
            title: "Titel",
            publishedAt: Date(timeIntervalSince1970: 1_800_000_000),
            url: try #require(URL(string: "https://example.org/cover"))
        )
        let metrics = DigestMetrics(width: Self.size.width - insets.left - insets.right)
        let controller = UIHostingController(rootView: ScrollView {
            LazyVStack(spacing: 0) {
                DigestCover(
                    article: article,
                    feed: nil,
                    editionDate: article.publishedAt,
                    metrics: metrics,
                    fontFamily: .sfPro
                )
            }
        }
        .background(Color.white))
        controller.additionalSafeAreaInsets = insets

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.size)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        #expect(controller.view.safeAreaInsets.right >= insets.right)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: Self.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return try #require(image.cgImage)
    }

    private func brightness(of image: CGImage, x: Int, y: Int) throws -> Double {
        let pixel = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var rgba = [UInt8](repeating: 0, count: 4)
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try rgba.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return Double(Int(rgba[0]) + Int(rgba[1]) + Int(rgba[2])) / (3 * 255)
    }
}
