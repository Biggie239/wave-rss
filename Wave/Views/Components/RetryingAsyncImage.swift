import SwiftUI
import UIKit

// MARK: - Retrying Async Image
//
// Wraps a downsampled URL load with bounded retries and a tap-to-retry
// affordance. Replaces SwiftUI's bare `AsyncImage` because:
//
//   1. AsyncImage decodes at full resolution on the main thread → jank.
//   2. AsyncImage stops trying after the first 404/timeout, so transient
//      failures leave the card stuck on the placeholder forever.
//
// Tapping the placeholder resets the retry counter, giving the user an
// explicit way out of a stuck card.

struct RetryingAsyncImage<Content: View, Placeholder: View>: View {
    let url: URL?
    /// Longer-edge target in **points** — multiplied by `displayScale` before
    /// being passed to `FeedImageDownsampler` (which takes device pixels).
    /// Default 400 pt covers a full-width card (≈ 1 200 px on 3× displays).
    let targetSize: CGFloat
    let content: (Image) -> Content
    let placeholder: () -> Placeholder
    /// Override for tests. Production uses `FeedImageDownsampler.thumbnail`.
    let loadThumbnail: RetryingImageFetch.ThumbnailLoader
    /// Called with the failed URL once the bounded retries are used up. Lets
    /// a caller that has a layout without the image switch to it instead of
    /// keeping a placeholder.
    let onLoadFailed: ((URL) -> Void)?

    @State private var image: UIImage?
    @State private var isRetrying = false
    @State private var loadFailed = false
    /// Bumped by the tap-to-retry affordance. Part of `taskKey` so the
    /// `.task(id:)` modifier re-fires `load()` even when the URL hasn't
    /// changed. Kept out of the retry inner loop so a successful retry
    /// does not change `taskKey` (and therefore does not re-trigger
    /// the task that would clear the image and refetch — Codex P1
    /// round 2, PR #7).
    @State private var taskNonce: UInt = 0

    @Environment(\.displayScale) private var displayScale

    init(
        url: URL?,
        targetSize: CGFloat = 400,
        loadThumbnail: @escaping RetryingImageFetch.ThumbnailLoader = { url, pixels in
            await FeedImageDownsampler.thumbnail(for: url, maxPixelSize: pixels)
        },
        onLoadFailed: ((URL) -> Void)? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.targetSize = targetSize
        self.loadThumbnail = loadThumbnail
        self.onLoadFailed = onLoadFailed
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let image {
                content(Image(uiImage: image))
            } else if loadFailed {
                placeholder()
                    .contentShape(Rectangle())
                    .onTapGesture { resetAndRetry() }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(String(localized: "Bild erneut laden"))
                    .accessibilityHint(String(localized: "Tippen, um das Bild erneut zu laden"))
            } else {
                ZStack {
                    placeholder()
                    if isRetrying {
                        ProgressView()
                            .scaleEffect(0.7)
                            .tint(.secondary)
                    }
                }
            }
        }
        .task(id: taskKey) {
            await load(scale: displayScale)
        }
    }

    private var taskKey: String {
        "\(url?.absoluteString ?? "nil")-\(taskNonce)"
    }

    private func load(scale: CGFloat) async {
        guard let url else {
            image = nil
            loadFailed = false
            isRetrying = false
            return
        }
        // A fresh task ⇒ fresh slate. Clear any stale image from the
        // previous URL / retry-tap so the placeholder shows while we
        // refetch. Retry counting lives in `RetryingImageFetch` so a
        // successful retry does NOT change `taskKey` and re-fire this
        // task (Codex P1 round 2, PR #7).
        image = nil
        loadFailed = false
        isRetrying = false

        let pixelTarget = targetSize * scale
        let outcome = await RetryingImageFetch.fetch(
            url: url,
            pixelTarget: pixelTarget,
            loadThumbnail: loadThumbnail,
            onRetryScheduled: { isRetrying = true }
        )
        switch outcome {
        case .image(let loaded):
            image = loaded
            isRetrying = false
            loadFailed = false
        case .failed:
            isRetrying = false
            loadFailed = true
            onLoadFailed?(url)
        case .cancelled:
            return
        }
    }

    private func resetAndRetry() {
        loadFailed = false
        isRetrying = false
        taskNonce &+= 1
    }
}

// MARK: - Convenience Initializers

extension RetryingAsyncImage where Content == Image, Placeholder == Color {
    init(url: URL?) {
        self.init(
            url: url,
            content: { $0 },
            placeholder: { Color.gray.opacity(0.2) }
        )
    }
}

extension RetryingAsyncImage where Placeholder == EmptyView {
    init(
        url: URL?,
        targetSize: CGFloat = 400,
        @ViewBuilder content: @escaping (Image) -> Content
    ) {
        self.init(
            url: url,
            targetSize: targetSize,
            content: content,
            placeholder: { EmptyView() }
        )
    }
}

// MARK: - Cropped Fill Image

/// Fills whatever frame it is given by cropping `image`, never by stretching it.
///
/// `aspectRatio(16/9, contentMode: .fill)` on a resizable image forces the
/// image itself to 16:9 and distorts every other format. Here the frame comes
/// from the container, so a very wide image cannot widen the layout either.
struct CroppedFillImage: View {
    let image: Image

    var body: some View {
        Color.clear
            .overlay {
                image
                    .resizable()
                    .scaledToFill()
                    .allowsHitTesting(false)
            }
            .clipped()
            .contentShape(Rectangle())
    }
}

// MARK: - Article Image View

struct ArticleImageView: View {
    let url: URL?
    let aspectRatio: CGFloat
    let targetSize: CGFloat

    init(url: URL?, aspectRatio: CGFloat = 16/9, targetSize: CGFloat = 400) {
        self.url = url
        self.aspectRatio = aspectRatio
        self.targetSize = targetSize
    }

    var body: some View {
        RetryingAsyncImage(url: url, targetSize: targetSize) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle()
                .fill(Color.clear)
                .waveLiquidGlass(tier: .container, shape: Rectangle())
                .overlay {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                }
        }
        .aspectRatio(aspectRatio, contentMode: .fill)
        .clipped()
    }
}

// MARK: - Preview

#Preview("RetryingAsyncImage") {
    VStack(spacing: 20) {
        RetryingAsyncImage(
            url: URL(string: "https://picsum.photos/200/200")
        ) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            Color.gray.opacity(0.2)
        }
        .frame(width: 150, height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 12))

        RetryingAsyncImage(
            url: URL(string: "https://invalid-url-that-will-fail.com/image.jpg")
        ) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle()
                .fill(Color.orange.opacity(0.2))
                .overlay {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
        }
        .frame(width: 150, height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 12))

        ArticleImageView(url: URL(string: "https://picsum.photos/400/225"))
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    .padding()
}
