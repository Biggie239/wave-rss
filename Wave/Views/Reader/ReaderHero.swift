import SwiftUI

/// Cinematic hero for the reader: full-bleed lead image, dark gradient overlay,
/// and the source label + reading-time pill anchored to the bottom. The article
/// headline now renders below the image in the reader body (see `ReaderView`),
/// not as an overlay. Hidden by the parent (`ReaderView`) when the article has
/// no image or the image failed to load (`ReaderHeroPolicy`).
struct ReaderHero: View {
    let imageURL: URL
    let sourceLabel: String?
    let readingMinutes: Int?
    /// The image at this URL could not be loaded. The parent drops the hero
    /// and shows the reader without one, instead of a tall black block (B-045).
    var onImageFailed: ((URL) -> Void)? = nil

    private let baseHeight: CGFloat = 340
    /// Point target for the hero image. `RetryingAsyncImage` multiplies by
    /// the display scale itself, so this must be in points: 420 pt covers a
    /// full-width hero (≈ 402 pt on iPhone 17 Pro) with a small buffer,
    /// landing at ≈ 1 260 px on a 3× display.
    private let heroPointTarget: CGFloat = 420

    var body: some View {
        // `AsyncImage(...).scaledToFill()` reports its content's *natural*
        // size when proposed an unbounded frame — that propagates back
        // through the ZStack and inflates the parent layout horizontally
        // (Reader content shifted left + overflows both screen edges).
        // The fix: anchor the image to a `Color.clear` of explicit frame
        // (parent-relative width × `baseHeight`), then place the image as
        // an `.overlay` so it can fill+clip without ever proposing its
        // natural size up the layout chain.
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: baseHeight)
                .overlay {
                    // Use the same downsampling pipeline as article cards so
                    // full-resolution decodes don't hitch on reader open/first
                    // scroll (bare AsyncImage was decoding at native resolution).
                    RetryingAsyncImage(url: imageURL, targetSize: heroPointTarget, onLoadFailed: onImageFailed) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        Color.black
                    }
                }
                .clipped()

            gradientOverlay

            metaOverlay
                .padding(.horizontal, 18)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .frame(height: baseHeight)
        .clipped()
        // F-015: extend hero under vertical system bars / adjacent columns.
        .waveBackgroundExtensionEffect()
    }

    // MARK: - Pieces

    private var gradientOverlay: some View {
        LinearGradient(
            colors: [
                Color.clear,
                Color.black.opacity(0.5),
                Color.black.opacity(0.88)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var metaOverlay: some View {
        HStack(spacing: 6) {
            if let sourceLabel, !sourceLabel.isEmpty {
                Text(sourceLabel)
                    .font(.caption2.weight(.heavy))
                    .tracking(1.1)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.orange)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if sourceLabel != nil, readingMinutes != nil {
                Text(verbatim: "·")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Color.white.opacity(0.4))
            }

            if let readingMinutes {
                readingTimePill(minutes: readingMinutes)
            }

            Spacer(minLength: 0)
        }
    }

    private func readingTimePill(minutes: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "clock")
                .font(.caption2.weight(.semibold))
            Text("\(minutes) Min.")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.15))
        )
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.18), lineWidth: 0.5)
        )
    }
}

/// Whether the reader uses the hero layout (full-bleed image, floating nav)
/// or the plain one (navigation bar, source label above the title).
enum ReaderHeroPolicy {
    /// The failure belongs to one URL, not to the article: a later image
    /// (high-res upgrade, full-text extraction) gets its own attempt.
    nonisolated static func showsHero(imageURL: URL?, failedImageURL: URL?) -> Bool {
        guard let imageURL else { return false }
        return imageURL != failedImageURL
    }

    /// Coordinate space of the reader's outer container. That container keeps
    /// the safe area, so its top edge is the lower edge of the top bar zone
    /// (status bar plus navigation bar) in every layout.
    static let readerSpace = "reader.root"

    /// While the hero photo still reaches below the top bar zone, the soft
    /// scroll-edge effect only lays a grey veil over it. It stays off there
    /// and comes back once text scrolls beneath the bar.
    nonisolated static func heroCoversTopEdge(heroBottom: CGFloat, topBarZoneBottom: CGFloat) -> Bool {
        heroBottom > topBarZoneBottom
    }
}
