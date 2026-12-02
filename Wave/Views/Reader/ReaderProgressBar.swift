import SwiftUI

/// 3pt accent-coloured top bar that fills left-to-right with reading progress.
/// Pinned to the top of the safe area (above status bar via `ignoresSafeArea`).
struct ReaderProgressBar: View {
    /// 0...1
    let progress: Double
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Color.clear
                Rectangle()
                    .fill(tint)
                    .frame(width: geometry.size.width * clampedProgress)
                    .animation(.linear(duration: 0.1), value: clampedProgress)
            }
        }
        .frame(height: 3)
        .allowsHitTesting(false)
    }

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }
}
