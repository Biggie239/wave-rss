import SwiftUI

/// Lets readers of a non-English catalog add the English feeds to the
/// recommendations. Shown in onboarding and when adding a feed.
struct EnglishFeedsToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text("Auch englische Quellen zeigen")
                .font(.callout)
        }
        .tint(DesignTokens.Colors.accent)
        // The switch draws slightly past its frame; keep it inside the column.
        .padding(.trailing, DesignTokens.Spacing.xs)
    }
}
