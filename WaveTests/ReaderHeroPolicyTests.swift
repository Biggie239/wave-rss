import Foundation
import Testing
@testable import Wave

/// B-045: a hero image that fails to load left a tall black block.
struct ReaderHeroPolicyTests {
    private let thumbnail = URL(string: "https://example.org/thumb.jpg")!
    private let highRes = URL(string: "https://example.org/large.jpg")!

    @Test func articleWithALoadableImageUsesTheHero() {
        #expect(ReaderHeroPolicy.showsHero(imageURL: thumbnail, failedImageURL: nil))
    }

    @Test func failedImageFallsBackToThePlainReader() {
        #expect(!ReaderHeroPolicy.showsHero(imageURL: thumbnail, failedImageURL: thumbnail))
    }

    @Test func articleWithoutAnImageNeverUsesTheHero() {
        #expect(!ReaderHeroPolicy.showsHero(imageURL: nil, failedImageURL: nil))
        #expect(!ReaderHeroPolicy.showsHero(imageURL: nil, failedImageURL: thumbnail))
    }

    /// The article can get a better image after the first one failed
    /// (high-res upgrade, full-text extraction). That one gets its own try,
    /// and a failure reported late for the old URL cannot hide it.
    @Test func aNewImageAfterAFailureIsTriedAgain() {
        #expect(ReaderHeroPolicy.showsHero(imageURL: highRes, failedImageURL: thumbnail))
    }

    /// The soft top scroll-edge effect laid a grey veil over the hero photo.
    /// It stays off while the photo reaches below the top bar zone, whatever
    /// height that zone has (iPhone bar, iPad detail pane, large text).
    @Test(arguments: [CGFloat(54), 106, 150])
    func topEdgeVeilStaysOffWhileTheHeroReachesBelowTheBar(barBottom: CGFloat) {
        #expect(ReaderHeroPolicy.heroCoversTopEdge(heroBottom: 340, topBarZoneBottom: barBottom))
        #expect(ReaderHeroPolicy.heroCoversTopEdge(heroBottom: barBottom + 1, topBarZoneBottom: barBottom))
    }

    @Test(arguments: [CGFloat(54), 106, 150])
    func topEdgeEffectReturnsOnceTheHeroLeavesTheBar(barBottom: CGFloat) {
        #expect(!ReaderHeroPolicy.heroCoversTopEdge(heroBottom: barBottom, topBarZoneBottom: barBottom))
        #expect(!ReaderHeroPolicy.heroCoversTopEdge(heroBottom: barBottom - 200, topBarZoneBottom: barBottom))
    }
}
