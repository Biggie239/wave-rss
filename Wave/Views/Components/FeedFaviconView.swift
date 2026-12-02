import SwiftUI

/// Reusable favicon view for RSS feeds with retry logic and colored initials fallback.
struct FeedFaviconView: View {
    let feed: RSSFeed
    var size: CGFloat = 28
    var cornerRadius: CGFloat = 6

    /// Deterministic color based on feed URL hash
    private var fallbackColor: Color {
        let colors: [Color] = [
            .red, .orange, .yellow, .green, .mint,
            .teal, .cyan, .blue, .indigo, .purple, .pink
        ]
        let hash = abs(feed.url.absoluteString.hashValue)
        return colors[hash % colors.count]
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
