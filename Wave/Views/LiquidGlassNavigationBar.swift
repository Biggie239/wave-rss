import SwiftUI

/// Liquid Glass Navigation Bar - Apple-inspired glass-morphism design
/// Replaces standard NavigationBar with custom glass effect
struct LiquidGlassNavigationBar: View {
    let title: String
    var leadingItems: [NavigationBarItem] = []
    var trailingItems: [NavigationBarItem] = []
    var showBackButton: Bool = false
    var onBack: (() -> Void)?
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 8) {
                    barContent
                }
            } else {
                barContent
            }
        }
    }

    private var barContent: some View {
        HStack(spacing: 12) {
            // Leading items (back button or custom buttons)
            HStack(spacing: 8) {
                if showBackButton {
                    Button {
                        onBack?() ?? dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                            .waveLiquidGlass(tier: .control, shape: Circle())
                    }
                    .buttonStyle(.plain)
                }
                
                ForEach(leadingItems) { item in
                    navigationButton(item)
                }
            }
            
            Spacer()
            
            // Title (centered)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            
            Spacer()
            
            // Trailing items
            HStack(spacing: 8) {
                ForEach(trailingItems) { item in
                    navigationButton(item)
                }
                
                // Spacer to balance back button width if needed
                if showBackButton && trailingItems.isEmpty {
                    Color.clear.frame(width: 32, height: 32)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(height: 52)
        .background {
            LiquidGlassBackground()
        }
    }
    
    @ViewBuilder
    private func navigationButton(_ item: NavigationBarItem) -> some View {
        Button {
            item.action()
        } label: {
            Group {
                if let systemImage = item.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 17, weight: .medium))
                } else if let text = item.text {
                    Text(text)
                        .font(.system(size: 15, weight: .medium))
                } else if let image = item.image {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                }
            }
            .foregroundStyle(item.tint ?? .primary)
            .frame(width: 32, height: 32)
            .waveLiquidGlass(tier: .control, shape: Circle())
        }
        .buttonStyle(.plain)
        .disabled(item.isDisabled)
        .opacity(item.isDisabled ? 0.5 : 1.0)
    }
}

/// Liquid Glass Background with multi-layer effect
struct LiquidGlassBackground: View {
    var body: some View {
        Color.clear
            .waveLiquidGlass(tier: .chrome, shape: Rectangle())
    }
}

/// Navigation Bar Item Model
struct NavigationBarItem: Identifiable {
    let id = UUID()
    var systemImage: String?
    var text: String?
    var image: Image?
    var tint: Color?
    var isDisabled: Bool = false
    var action: () -> Void
    
    static func icon(_ systemImage: String, tint: Color? = nil, action: @escaping () -> Void) -> NavigationBarItem {
        NavigationBarItem(systemImage: systemImage, tint: tint, action: action)
    }
    
    static func text(_ text: String, tint: Color? = nil, action: @escaping () -> Void) -> NavigationBarItem {
        NavigationBarItem(text: text, tint: tint, action: action)
    }
    
    static func image(_ image: Image, tint: Color? = nil, action: @escaping () -> Void) -> NavigationBarItem {
        NavigationBarItem(image: image, tint: tint, action: action)
    }
}
