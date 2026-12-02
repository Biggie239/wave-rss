import SwiftUI

enum DataManagementMessageStyle {
    case success
    case warning
    case error
}

struct DataManagementSection: View {
    let isDeletingData: Bool
    let deletingStatus: LocalizedStringResource
    let deleteResultMessage: LocalizedStringResource?
    let deleteResultStyle: DataManagementMessageStyle
    let operationError: String?
    let onDeleteAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text("Datenverwaltung")
                .font(DesignTokens.Typography.label)

            Button {
                onDeleteAll()
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(.red)
                    Text("Alle Daten löschen & zurücksetzen")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.red)
                    Text("Entfernt alle lokalen Daten; optional auch iCloud")
                        .font(DesignTokens.Typography.smallCaption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md)
                        .stroke(.red.opacity(0.2), lineWidth: 0.5)
                )
            }
            .disabled(isDeletingData)

            if isDeletingData {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text(deletingStatus)
                        .font(DesignTokens.Typography.smallCaption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }

            if let message = deleteResultMessage {
                DataManagementResultRow(
                    icon: deleteResultStyle == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    style: deleteResultStyle,
                    message: message
                )
            } else if let operationError {
                DataManagementResultRow(
                    icon: "exclamationmark.triangle.fill",
                    style: .error,
                    verbatimMessage: operationError
                )
            }
        }
        .padding(DesignTokens.Spacing.lg)
        .glassCard(padding: false)
    }
}

private struct DataManagementResultRow: View {
    let icon: String
    let style: DataManagementMessageStyle
    var message: LocalizedStringResource?
    var verbatimMessage: String?

    var body: some View {
        let color: Color = switch style {
        case .success: .green
        case .warning: .orange
        case .error: .red
        }
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(color)
            if let message {
                Text(message)
                    .font(DesignTokens.Typography.smallCaption)
                    .foregroundStyle(color)
            } else if let verbatimMessage {
                Text(verbatim: verbatimMessage)
                    .font(DesignTokens.Typography.smallCaption)
                    .foregroundStyle(color)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
