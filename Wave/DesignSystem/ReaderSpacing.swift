import SwiftUI

/// Spacing tokens for the article reader
/// Based on an 8pt grid system for consistent visual rhythm
struct ReaderSpacing {
    // Base unit for spacing calculations
    static let unit: CGFloat = 8

    // Block-level spacing (between content blocks)
    struct Block {
        static let tight: CGFloat = unit * 1.5   // 12pt - compact mode
        static let normal: CGFloat = unit * 2.5  // 20pt - comfortable mode
        static let relaxed: CGFloat = unit * 4   // 32pt - spacious mode
    }

    // Paragraph internal spacing
    struct Paragraph {
        static let lineHeightRange: ClosedRange<CGFloat> = 1.4...2.0
        static let firstLineIndent: CGFloat = 0  // Modern: no indent
    }

    // Special block spacing (extra breathing room)
    struct Special {
        static let beforeHeading: CGFloat = unit * 3  // 24pt
        static let afterHeading: CGFloat = unit * 1.5 // 12pt
        static let blockquoteInset: CGFloat = unit * 2 // 16pt
        static let listItemGap: CGFloat = unit        // 8pt
    }
}

/// Reader density modes for different reading preferences
/// - compact: Dense layout for quick scanning (news, short articles)
/// - comfortable: Balanced layout for general reading (default)
/// - spacious: Relaxed layout for long-form content and focus reading
enum ReaderDensity: String, CaseIterable, Codable {
    case compact
    case comfortable
    case spacious

    /// Spacing between content blocks
    var blockSpacing: CGFloat {
        switch self {
        case .compact: return ReaderSpacing.Block.tight      // 12pt
        case .comfortable: return ReaderSpacing.Block.normal // 20pt
        case .spacious: return ReaderSpacing.Block.relaxed   // 32pt
        }
    }

    /// Line height multiplier (relative to font size)
    var lineHeight: CGFloat {
        switch self {
        case .compact: return 1.4
        case .comfortable: return 1.6
        case .spacious: return 1.8
        }
    }

    /// User-facing display name
    var displayName: String {
        switch self {
        case .compact: return String(localized: "Kompakt")
        case .comfortable: return String(localized: "Komfortabel")
        case .spacious: return String(localized: "Großzügig")
        }
    }

    /// Icon for the density mode
    var icon: String {
        switch self {
        case .compact: return "text.alignleft"
        case .comfortable: return "text.justify"
        case .spacious: return "text.justify.leading"
        }
    }
}

// MARK: - Reader Presets (Typography Sizes)

/// Reader presets for consistent typography across all articles
/// Provides base font size with consistent heading scale ratios
enum ReaderPreset: String, CaseIterable, Codable {
    case compact   // Small: 15pt base
    case normal    // Default: 17pt base
    case large     // Large: 20pt base

    /// Base body font size in points
    var baseSize: CGFloat {
        switch self {
        case .compact: return 15
        case .normal: return 17
        case .large: return 20
        }
    }

    /// Default line spacing for the preset
    var lineSpacing: CGFloat {
        switch self {
        case .compact: return 6
        case .normal: return 10
        case .large: return 14
        }
    }

    // Consistent heading scale ratios (same for all presets)
    static let h1Scale: CGFloat = 1.53  // ~26pt at 17pt base
    static let h2Scale: CGFloat = 1.29  // ~22pt at 17pt base
    static let h3Scale: CGFloat = 1.12  // ~19pt at 17pt base
    static let h4Scale: CGFloat = 1.0   // Same as body

    /// Calculate heading size for a given level
    func headingSize(for level: Int) -> CGFloat {
        switch level {
        case 1: return baseSize * ReaderPreset.h1Scale
        case 2: return baseSize * ReaderPreset.h2Scale
        case 3: return baseSize * ReaderPreset.h3Scale
        case 4: return baseSize * ReaderPreset.h4Scale
        default: return baseSize
        }
    }

    /// User-facing display name
    var displayName: String {
        switch self {
        case .compact: return String(localized: "Kompakt")
        case .normal: return String(localized: "Normal")
        case .large: return String(localized: "Groß")
        }
    }

    /// Description of the preset
    var description: String {
        switch self {
        case .compact: return String(localized: "Kleiner Text für schnelles Scannen")
        case .normal: return String(localized: "Ausgewogene Größe für allgemeines Lesen")
        case .large: return String(localized: "Größerer Text für entspanntes Lesen")
        }
    }

    /// Icon for the preset
    var icon: String {
        switch self {
        case .compact: return "textformat.size.smaller"
        case .normal: return "textformat.size"
        case .large: return "textformat.size.larger"
        }
    }
}
