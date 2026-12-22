import SwiftUI
import Testing
import UIKit
@testable import Wave

/// Cards under "Entdecken" start their content at the same inset, however
/// short or long the feed's name and description are.
@MainActor
struct RecommendedFeedCardLayoutTests {
    private static let inset = 12

    @Test("Content starts at the card's left inset", arguments: [
        ("Olé", "Sport"),
        ("Hipertextual", "Tecnología, ciencia y cultura"),
        ("Cuaderno de Cultura Científica", "Divulgación de la Universidad del País Vasco y mucho más"),
    ])
    func contentIsLeftAligned(title: String, description: String) throws {
        let feed = RecommendedFeed(title: title, url: "https://example.org/feed", description: description)
        let renderer = ImageRenderer(content: RecommendedFeedCard(feed: feed) {})
        renderer.scale = 1
        let start = try firstContentColumn(in: #require(renderer.cgImage))

        // Glyphs may sit a point or two inside their own frame.
        #expect((Self.inset...Self.inset + 3).contains(start), "Content starts at \(start)")
    }

    /// Leftmost column, on the rows between the rounded corners, that differs
    /// from the card's background.
    private func firstContentColumn(in image: CGImage) throws -> Int {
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
        func pixel(_ x: Int, _ y: Int) -> [Int] {
            (0..<3).map { Int(pixels[(y * width + x) * 4 + $0]) }
        }
        let background = pixel(4, height / 2)
        return try #require((4..<width).first { x in
            (20..<height - 20).contains { y in
                zip(pixel(x, y), background).contains { abs($0 - $1) > 40 }
            }
        })
    }
}
