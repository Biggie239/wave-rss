import SwiftUI

struct ParticleEffectView: View {
    var particleCount: Int = 8
    var color: Color = .orange
    var maxSize: CGFloat = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation) { timeline in
                let now = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    for i in 0..<particleCount {
                        let seed = Double(i) * 137.508
                        let x = size.width * (0.2 + 0.6 * fract(sin(seed) * 43758.5453))
                        let baseY = size.height * (0.1 + 0.8 * fract(sin(seed * 2.0) * 22578.1459))
                        let drift = sin(now * 0.3 + seed) * 20
                        let y = baseY + drift
                        let particleSize = maxSize * (0.5 + 0.5 * fract(sin(seed * 3.0) * 11234.0))
                        let opacity = 0.3 + 0.4 * (0.5 + 0.5 * sin(now * 0.5 + seed))

                        let rect = CGRect(
                            x: x - particleSize / 2,
                            y: y - particleSize / 2,
                            width: particleSize,
                            height: particleSize
                        )
                        var particleContext = context
                        particleContext.opacity = opacity
                        particleContext.addFilter(.blur(radius: particleSize * 0.8))
                        particleContext.fill(Circle().path(in: rect), with: .color(color))
                    }
                }
            }
        }
    }

    private func fract(_ value: Double) -> Double {
        value - floor(value)
    }
}
