import SwiftUI

enum ArticleListDensity: String, CaseIterable, Hashable {
    case comfortable
    case compact

    /// Decode helper for unknown/missing raw values. Typed `@AppStorage(ArticleListDensity)`
    /// already falls back to its wrapped default; keep this for explicit decode paths and tests.
    static func resolved(from rawValue: String?) -> ArticleListDensity {
        rawValue.flatMap(ArticleListDensity.init(rawValue:)) ?? .comfortable
    }

    var displayName: LocalizedStringResource {
        switch self {
        case .comfortable: "Komfortabel"
        case .compact: "Kompakt"
        }
    }

    var icon: String {
        switch self {
        case .comfortable: return "rectangle.grid.1x2"
        case .compact: return "list.bullet"
        }
    }
}

struct ArticleListDensityMenu: View {
    @AppStorage(Constants.UserDefaultsKeys.articleListDensity)
    private var density: ArticleListDensity = .comfortable

    var body: some View {
        Picker(selection: $density) {
            ForEach(ArticleListDensity.allCases, id: \.self) { option in
                Label(option.displayName, systemImage: option.icon)
                    .tag(option)
            }
        } label: {
            Label("Darstellung", systemImage: "rectangle.grid.1x2")
        }
    }
}
