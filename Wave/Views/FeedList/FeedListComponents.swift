import SwiftUI

// MARK: - Folder Chip

struct FolderChip: View {
    @Environment(\.waveAccentFill) private var waveAccentFill
    let name: String
    let color: String?
    let isSelected: Bool
    let action: () -> Void
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @ScaledMetric(relativeTo: .subheadline) private var colorDotSize: CGFloat = 12

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color {
                    Circle()
                        .fill(Color(hex: color))
                        .frame(width: colorDotSize, height: colorDotSize)
                }
                Text(name)
                    .font(fontFamily.scaledBodyFont(size: 14, weight: .medium, relativeTo: .subheadline))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(waveAccentFill)
                } else {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.clear)
                        .waveLiquidGlass(tier: .control, shape: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .buttonStyle(.plain)
    }
}
