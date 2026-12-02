import SwiftUI

/// Plain-text / degraded-fallback article body.
///
/// Large blobs (perf-seed ~100 KB, long extracted articles) are split into
/// chunks and rendered in a `LazyVStack` so off-screen text is not laid out
/// during aggressive flings. Short bodies stay a single `Text` for simplicity.
///
/// Multi-chunk stack spacing is `0` because `ReaderPlainTextChunker` keeps
/// blank-line separators (`\n\n`) inside the chunks — matching the prior
/// single-`Text` paragraph gaps.
///
/// Chunking runs synchronously in `body` so the first paint already uses the
/// lazy multi-chunk path — never a full-`Text` thrash followed by `onAppear`.
struct ReaderPlainTextBody: View {
    let text: String
    let font: Font
    let textColor: Color
    let lineSpacing: Double
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let _ = dynamicTypeSize
        let chunks = ReaderPlainTextChunker.identifiedChunks(from: text)

        if chunks.count <= 1 {
            Text(chunks.first?.text ?? text)
                .font(font)
                .foregroundStyle(textColor)
                .lineSpacing(lineSpacing)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(chunks) { chunk in
                    Text(chunk.text)
                        .font(font)
                        .foregroundStyle(textColor)
                        .lineSpacing(lineSpacing)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
