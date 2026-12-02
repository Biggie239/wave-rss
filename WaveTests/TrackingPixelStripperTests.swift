import Testing
import Foundation
import SwiftSoup
@testable import Wave

@MainActor
struct TrackingPixelStripperTests {

    // MARK: - Single-element shouldRemove

    private func img(from html: String) throws -> Element {
        let document = try SwiftSoup.parse(html)
        return try #require(document.select("img").first())
    }

    @Test(arguments: [
        "<img src=\"https://x.com/spacer\" width=\"1\" height=\"1\"/>",
        "<img src=\"https://x.com/spacer\" width=\"1px\" height=\"1px\"/>",
        "<img src=\"data:image/gif;base64,R0lGODlhAQABAAAAACw=\"/>",
        "<img src=\"https://www.facebook.com/tr?id=12345&ev=PageView\"/>",
        "<img src=\"https://www.google-analytics.com/collect?v=1\"/>",
        "<img src=\"https://b.scorecardresearch.com/p?c1=2\"/>",
        "<img src=\"https://pixel.wp.com/g.gif?v=ext&j=...\"/>",
        "<img src=\"https://x.com/photo.jpg\" style=\"display:none\"/>",
        "<img src=\"https://x.com/photo.jpg\" style=\"width:600px;visibility:hidden\"/>",
        "<img src=\"https://x.com/photo.jpg\" style=\"opacity:0\"/>",
    ])
    func removesTrackingImage(html: String) throws {
        let img = try img(from: html)
        #expect(TrackingPixelStripper.shouldRemove(img))
    }

    @Test func keepsLargeImage() throws {
        let img = try img(from: "<img src=\"https://x.com/photo.jpg\" width=\"800\" height=\"600\"/>")
        #expect(TrackingPixelStripper.shouldRemove(img) == false)
    }

    @Test func keepsLargeBase64Image() throws {
        // Long base64 strings represent real (small) images, not spacers.
        let realImage = "data:image/png;base64," + String(repeating: "A", count: 500)
        let img = try img(from: "<img src=\"\(realImage)\"/>")
        #expect(TrackingPixelStripper.shouldRemove(img) == false)
    }

    @Test func keepsPublisherCDNImageOnDomainNotInTrackerList() throws {
        // cdn.arstechnica.net hero photos must NOT be removed even though
        // the URL pattern (.net + tracker-ish path) could superficially
        // resemble a beacon.
        let img = try img(from: "<img src=\"https://cdn.arstechnica.net/wp-content/uploads/2024/12/hero.jpg\"/>")
        #expect(TrackingPixelStripper.shouldRemove(img) == false)
    }

    // MARK: - Document-level strip

    @Test func stripRemovesTrackersFromDocument() throws {
        let html = """
        <article>
          <p>Body</p>
          <img src="https://www.facebook.com/tr?id=1" width="1" height="1"/>
          <img src="https://cdn.publisher.com/hero.jpg" width="1200" height="800"/>
          <img src="https://pixel.wp.com/g.gif"/>
        </article>
        """
        let document = try SwiftSoup.parse(html)
        TrackingPixelStripper.strip(from: document)

        let remaining = try document.select("img").array()
        #expect(remaining.count == 1)
        #expect(try remaining.first?.attr("src") == "https://cdn.publisher.com/hero.jpg")
    }

    @Test func stripIsSafeOnEmptyDocument() throws {
        let document = try SwiftSoup.parse("<article><p>No images.</p></article>")
        TrackingPixelStripper.strip(from: document)
        #expect(try document.select("img").size() == 0)
    }
}
