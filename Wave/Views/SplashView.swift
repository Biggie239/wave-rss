import SwiftUI

struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var iconScale: CGFloat = 0.5
    @State private var iconOpacity: Double = 0
    @State private var textOpacity: Double = 0
    @State private var glowOpacity: Double = 0.3

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.black, Color(red: 0.15, green: 0.05, blue: 0.0), .orange.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            WaveCanvasView(
                waveColors: [
                    .orange.opacity(0.9),
                    Color(red: 1.0, green: 0.6, blue: 0.2).opacity(0.5),
                    .white.opacity(0.15)
                ],
                amplitudes: [35, 25, 12],
                frequencies: [1.2, 1.8, 2.4],
                speeds: [0.8, 1.1, 1.5]
            )
            .ignoresSafeArea()

            VStack(spacing: DesignTokens.Spacing.xxl) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [.orange.opacity(glowOpacity), .clear],
                                center: .center,
                                startRadius: 30,
                                endRadius: 100
                            )
                        )
                        .frame(width: 180, height: 180)

                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: DesignTokens.IconSize.xxxl))
                        .foregroundStyle(.white)
                }
                .scaleEffect(iconScale)
                .opacity(iconOpacity)

                Text("Wave Reader")
                    .font(DesignTokens.Typography.display)
                    .foregroundStyle(.white)
                    .opacity(textOpacity)

                Spacer()
                Spacer()
            }
        }
        .onAppear {
            if reduceMotion {
                iconScale = 1.0
                iconOpacity = 1.0
                textOpacity = 1.0
            } else {
                withAnimation(.spring(response: 0.8, dampingFraction: 0.6).delay(0.2)) {
                    iconScale = 1.0
                    iconOpacity = 1.0
                }
                withAnimation(.easeOut(duration: 0.5).delay(0.5)) {
                    textOpacity = 1.0
                }
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                    glowOpacity = 0.6
                }
            }
        }
    }
}
