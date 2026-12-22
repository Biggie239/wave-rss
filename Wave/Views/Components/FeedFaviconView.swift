import SwiftUI

/// Reusable favicon view for RSS feeds with retry logic and colored initials fallback.
struct FeedFaviconView: View {
    let feed: RSSFeed
    var size: CGFloat = 28
    var cornerRadius: CGFloat = 6

    private static let fallbackColors: [Color] = [
        .red, .orange, .yellow, .green, .mint,
        .teal, .cyan, .blue, .indigo, .purple, .pink
    ]

    /// Same feed, same color: on every launch and every device.
    private var fallbackColor: Color {
        Self.fallbackColors[Self.colorIndex(for: feed.url, colorCount: Self.fallbackColors.count)]
    }

    /// FNV-1a over the feed URL. `hashValue` is no option here: Swift seeds it
    /// anew for every process, so the colors changed with each launch (B-102).
    nonisolated static func colorIndex(for url: URL, colorCount: Int) -> Int {
        let hash = url.absoluteString.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { hash, byte in
            (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return Int(hash % UInt64(colorCount))
    }

    /// Extract initials from feed title (first 1-2 characters)
    private var initials: String {
        let words = feed.title.split(separator: " ")
        if words.count >= 2 {
            let first = words[0].prefix(1)
            let second = words[1].prefix(1)
            return "\(first)\(second)".uppercased()
        }
        return String(feed.title.prefix(2)).uppercased()
    }

    private var fontSize: CGFloat {
        size * 0.4
    }

    var body: some View {
        Group {
            if let faviconURL = feed.faviconURL {
                RetryingAsyncImage(url: faviconURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } placeholder: {
                    initialsView
                }
            } else {
                initialsView
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    private var initialsView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(fallbackColor.gradient)
            Text(initials)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
