import SwiftUI

/// Fullscreen image presentation with pinch-to-zoom (1×–4×), double-tap
/// toggle, and pan once zoomed. Tapped from a `.image` `ContentBlock`
/// inside `ContentBlockView`. Stays additive: the existing inline
/// AsyncImage rendering is unchanged; the sheet just gives the user a
/// way to read fine print without leaving the article.
///
/// Pagination across all of an article's images is intentionally out of
/// scope here — the article-list view doesn't currently surface "image
/// N of M" anywhere, and the wiring to feed all blocks into a single
/// per-image sheet is more invasive than the use case warrants for v1.
struct ImageLightboxView: View {
    let url: URL
    let caption: String?

    @Environment(\.dismiss) private var dismiss

    // Persistent zoom / pan committed at gesture-end so subsequent
    // gestures compose on top of the prior anchor.
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    static let minScale: CGFloat = 1.0
    static let maxScale: CGFloat = 4.0
    static let doubleTapZoomScale: CGFloat = 2.5

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack {
                    Color.black.ignoresSafeArea()

                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .empty:
                            ProgressView()
                                .tint(.white)
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .scaleEffect(scale)
                                .offset(offset)
                                .gesture(
                                    SimultaneousGesture(magnification, panWhenZoomed)
                                )
                                .onTapGesture(count: 2) {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        toggleZoom()
                                    }
                                }
                        case .failure:
                            VStack(spacing: 8) {
                                Image(systemName: "photo")
                                    .font(.system(size: 48))
                                Text(String(localized: "Bild konnte nicht geladen werden"))
                                    .font(.subheadline)
                            }
                            .foregroundStyle(.white)
                        @unknown default:
                            EmptyView()
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)

                    if let caption, !caption.isEmpty, scale <= 1.05 {
                        VStack {
                            Spacer()
                            Text(caption)
                                .font(.caption)
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    LinearGradient(
                                        colors: [.clear, Color.black.opacity(0.7)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                // F-015: caption stays above home-indicator and Duo camera/bezel regions.
                                .waveInteractiveSafeAreaPadding(.bottom)
                                .waveReservedRegionClearance()
                        }
                        .transition(.opacity)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "Fertig")) {
                        dismiss()
                    }
                    .foregroundStyle(.white)
                }
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: url) {
                        Label {
                            Text(String(localized: "Teilen"))
                        } icon: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                    .foregroundStyle(.white)
                }
            }
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(.black.opacity(0.6), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    // MARK: - Gestures

    private var magnification: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = clamp(lastScale * value)
            }
            .onEnded { _ in
                // Snap back to 1× when the user shrinks below the floor —
                // makes the dismissal-via-pinch-out feel intentional.
                if scale < 1.05 {
                    withAnimation(.spring) {
                        scale = 1
                        offset = .zero
                        lastOffset = .zero
                    }
                }
                lastScale = scale
            }
    }

    private var panWhenZoomed: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                guard scale > 1 else {
                    offset = .zero
                    lastOffset = .zero
                    return
                }
                lastOffset = offset
            }
    }

    // MARK: - Helpers

    private func clamp(_ value: CGFloat) -> CGFloat {
        max(Self.minScale * 0.7, min(Self.maxScale, value))
    }

    private func toggleZoom() {
        if scale > 1.05 {
            scale = 1
            lastScale = 1
            offset = .zero
            lastOffset = .zero
        } else {
            scale = Self.doubleTapZoomScale
            lastScale = Self.doubleTapZoomScale
        }
    }
}
