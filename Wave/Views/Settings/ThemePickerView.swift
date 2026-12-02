import SwiftUI

// MARK: - Theme Picker View

struct ThemePickerView: View {
    @AppStorage(Constants.UserDefaultsKeys.readingTheme) private var selectedTheme: ReadingTheme = .light
    @Environment(\.colorScheme) private var colorScheme

    /// Themes matching the current color scheme
    private var availableThemes: [ReadingTheme] {
        let isDark = colorScheme == .dark
        return ReadingTheme.allCases.filter { $0.isDark == isDark }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Lesethema")
                    .font(DesignTokens.Typography.label)
                Text("Wähle ein Farbschema passend zum aktuellen Modus")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 12)], spacing: 12) {
                ForEach(availableThemes, id: \.self) { theme in
                    ThemePreviewCell(
                        theme: theme,
                        isSelected: selectedTheme == theme
                    ) {
                        withAnimation(DesignTokens.Animation.spring) {
                            selectedTheme = theme
                        }
                    }
                }
            }
        }
        .onChange(of: colorScheme) { _, newScheme in
            // Auto-switch to a matching theme when appearance mode changes
            let isDark = newScheme == .dark
            if selectedTheme.isDark != isDark {
                withAnimation(DesignTokens.Animation.spring) {
                    selectedTheme = isDark ? .dark : .light
                }
            }
        }
    }
}

// MARK: - Theme Preview Cell

private struct ThemePreviewCell: View {
    let theme: ReadingTheme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                // Color preview rectangle
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(theme.backgroundColor)
                        .frame(height: 60)

                    // Visual bars representing theme colors
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(theme.textColor)
                            .frame(height: 4)
                            .padding(.horizontal, 10)

                        RoundedRectangle(cornerRadius: 2)
                            .fill(theme.secondaryTextColor)
                            .frame(height: 4)
                            .padding(.horizontal, 14)

                        RoundedRectangle(cornerRadius: 2)
                            .fill(theme.accentColor)
                            .frame(height: 4)
                            .padding(.horizontal, 18)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            isSelected ? theme.accentColor : Color.clear,
                            lineWidth: 2
                        )
                )

                // Label
                HStack(spacing: 3) {
                    Image(systemName: theme.icon)
                        .font(.caption2)
                    Text(theme.displayName)
                        .font(.system(size: 11, weight: isSelected ? .bold : .regular))
                }
                .foregroundStyle(isSelected ? DesignTokens.Colors.accent : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Font Picker View

struct FontPickerView: View {
    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro

    var body: some View {
        HStack {
            Text("Schriftart")
                .font(DesignTokens.Typography.label)

            Spacer()

            Picker("Schriftart", selection: $fontFamily) {
                ForEach(ReaderFontFamily.allCases, id: \.self) { family in
                    Text(family.displayName)
                        .tag(family)
                }
            }
            .pickerStyle(.menu)
            .tint(DesignTokens.Colors.accent)
        }
    }
}
