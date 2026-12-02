import SwiftUI

// MARK: - Supporting Views

struct StatRow: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Text(value)
                .font(DesignTokens.Typography.label)
                .foregroundStyle(DesignTokens.Colors.accent)
        }
    }
}

struct PolicySection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text(title)
                .font(DesignTokens.Typography.label)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)

            content()
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
        }
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: false)
    }
}

struct BulletPoint: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: "•")
            Text(text)
        }
        .font(DesignTokens.Typography.caption)
        .foregroundStyle(.secondary)
    }
}

struct SyncDataItem: View {
    let icon: String
    let label: LocalizedStringKey

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(DesignTokens.Colors.accent)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(label)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(DesignTokens.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
