import SwiftUI

enum LiquidGlassTier {
    case chrome
    case control
    case container
    case emphasis
}

struct LiquidGlassStyle {
    let fallbackMaterial: Material
    let borderOpacity: Double
    let topHighlightOpacity: Double
    let reflectionOpacity: Double
    let shadowPrimaryOpacity: Double
    let shadowPrimaryRadius: CGFloat
    let shadowPrimaryYOffset: CGFloat
    let shadowSecondaryOpacity: Double
    let shadowSecondaryRadius: CGFloat
    let shadowSecondaryYOffset: CGFloat
}

extension LiquidGlassStyle {
    static func style(for tier: LiquidGlassTier) -> LiquidGlassStyle {
        switch tier {
        case .chrome:
            return LiquidGlassStyle(
                fallbackMaterial: .ultraThinMaterial,
                borderOpacity: 0.13,
                topHighlightOpacity: 0.20,
                reflectionOpacity: 0.08,
                shadowPrimaryOpacity: 0.045,
                shadowPrimaryRadius: 12,
                shadowPrimaryYOffset: 6,
                shadowSecondaryOpacity: 0.026,
                shadowSecondaryRadius: 24,
                shadowSecondaryYOffset: 12
            )
        case .control:
            return LiquidGlassStyle(
                fallbackMaterial: .thinMaterial,
                borderOpacity: 0.11,
                topHighlightOpacity: 0.14,
                reflectionOpacity: 0.04,
                shadowPrimaryOpacity: 0.030,
                shadowPrimaryRadius: 6,
                shadowPrimaryYOffset: 3,
                shadowSecondaryOpacity: 0.016,
                shadowSecondaryRadius: 11,
                shadowSecondaryYOffset: 5
            )
        case .container:
            return LiquidGlassStyle(
                fallbackMaterial: .ultraThinMaterial,
                borderOpacity: 0.090,
                topHighlightOpacity: 0.10,
                reflectionOpacity: 0.04,
                shadowPrimaryOpacity: 0.024,
                shadowPrimaryRadius: 7,
                shadowPrimaryYOffset: 3,
                shadowSecondaryOpacity: 0.013,
                shadowSecondaryRadius: 13,
                shadowSecondaryYOffset: 7
            )
        case .emphasis:
            return LiquidGlassStyle(
                fallbackMaterial: .regularMaterial,
                borderOpacity: 0.17,
                topHighlightOpacity: 0.23,
                reflectionOpacity: 0.09,
                shadowPrimaryOpacity: 0.048,
                shadowPrimaryRadius: 8,
                shadowPrimaryYOffset: 4,
                shadowSecondaryOpacity: 0.030,
                shadowSecondaryRadius: 18,
                shadowSecondaryYOffset: 9
            )
        }
    }
}
