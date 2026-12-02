import SwiftUI

/// Dimmed overlay while the returning-user CloudKit probe runs.
struct ReturningUserProbeOverlay: View {
    var message: String?

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView()
                Text(String(localized: "iCloud-Daten werden geladen…"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let message {
                    Text(message)
                        .font(.headline)
                }
            }
            .padding(24)
            .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: 16))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message ?? String(localized: "iCloud-Daten werden geladen…"))
    }
}
