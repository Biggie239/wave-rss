import SwiftUI

struct WaveCanvasView: View {
    var waveColors: [Color] = [
        .orange,
        .orange.opacity(0.5),
        .white.opacity(0.2)
    ]
    var amplitudes: [CGFloat] = [30, 20, 10]
    var frequencies: [CGFloat] = [1.5, 2.0, 2.5]
    var speeds: [CGFloat] = [1.0, 1.3, 1.7]
    var verticalOffset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            staticWaves
        } else {
            animatedWaves
        }
    }

    private var staticWaves: some View {
        Canvas { context, size in
            for i in 0..<waveColors.count {
                drawWave(
                    in: context,
                    size: size,
                    phase: 0,
                    amplitude: amplitudes[i],
                    frequency: frequencies[i],
                    color: waveColors[i],
                    index: i
                )
            }
        }
    }

    private var animatedWaves: some View {
        TimelineView(.animation) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for i in 0..<waveColors.count {
                    let phase = now * speeds[i]
                    drawWave(
                        in: context,
                        size: size,
                        phase: phase,
                        amplitude: amplitudes[i],
                        frequency: frequencies[i],
                        color: waveColors[i],
                        index: i
                    )
                }
            }
        }
    }

    private func drawWave(
        in context: GraphicsContext,
        size: CGSize,
        phase: Double,
        amplitude: CGFloat,
        frequency: CGFloat,
        color: Color,
        index: Int
    ) {
        var path = Path()
        let midY = size.height * 0.65 + verticalOffset + CGFloat(index) * 20
        let width = size.width

        path.move(to: CGPoint(x: 0, y: size.height))

        for x in stride(from: 0, through: width, by: 2) {
            let relativeX = x / width
            let sine = sin((relativeX * frequency * .pi * 2) + phase)
            let y = midY + sine * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
        }

        path.addLine(to: CGPoint(x: width, y: size.height))
        path.closeSubpath()

        context.fill(path, with: .color(color))
    }
}
