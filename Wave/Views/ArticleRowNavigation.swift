import SwiftUI

/// Owns the selected article ID for iPad three-column layout (F-008).
/// Injected only under `iPadContentView`; iPhone leaves the environment `nil`
/// and keeps `NavigationLink(value:)` pushes.
@MainActor
@Observable
final class IPadArticleSelectionModel {
    var selectedArticleID: UUID?
    /// Counts taps on list rows, including a second tap on the article that
    /// is already selected. Programmatic selection does not count: the rule
    /// for columns covering the reader (B-039) is for list taps only.
    private(set) var listPicks = 0

    /// Programmatic selection (intent route, layout continuity).
    func select(_ id: UUID) {
        selectedArticleID = id
    }

    /// The reader picked a row in the article list.
    func pickFromList(_ id: UUID) {
        selectedArticleID = id
        listPicks += 1
    }

    func clear() {
        selectedArticleID = nil
    }

    nonisolated deinit {}
}

private struct IPadArticleSelectionModelKey: EnvironmentKey {
    static let defaultValue: IPadArticleSelectionModel? = nil
}

/// Three-column detail request for Reading Insights. Nil on iPhone and in
/// two-column mode, where the chart button pushes a `NavigationLink` instead.
@MainActor
@Observable
final class IPadReadingInsightsPresentation {
    var isPresented = false

    func present() {
        isPresented = true
    }

    func dismiss() {
        isPresented = false
    }

    nonisolated deinit {}
}

/// Three-column article intents must drop Reading Insights first. Leaving it
/// armed makes the chart return after the routed article selection is cleared.
@MainActor
enum IPadThreeColumnArticleRoute {
    static func accept(
        articleID: UUID,
        selection: IPadArticleSelectionModel,
        readingInsights: IPadReadingInsightsPresentation
    ) {
        readingInsights.dismiss()
        selection.select(articleID)
    }
}

private struct IPadReadingInsightsPresentationKey: EnvironmentKey {
    static let defaultValue: IPadReadingInsightsPresentation? = nil
}

extension EnvironmentValues {
    var iPadArticleSelection: IPadArticleSelectionModel? {
        get { self[IPadArticleSelectionModelKey.self] }
        set { self[IPadArticleSelectionModelKey.self] = newValue }
    }

    var iPadReadingInsights: IPadReadingInsightsPresentation? {
        get { self[IPadReadingInsightsPresentationKey.self] }
        set { self[IPadReadingInsightsPresentationKey.self] = newValue }
    }
}

/// Opens an article via navigation push (iPhone) or column selection (iPad F-008).
struct ArticleRowNavigation<Label: View>: View {
    let article: Article
    @ViewBuilder var label: () -> Label
    @Environment(\.iPadArticleSelection) private var columnSelection
    @Environment(\.iPadReadingInsights) private var readingInsights

    var body: some View {
        if let columnSelection {
            let isSelected = columnSelection.selectedArticleID == article.id
            Button {
                readingInsights?.dismiss()
                columnSelection.pickFromList(article.id)
            } label: {
                label()
                    // Stroke overlay (not fill behind the card) so Comfortable/
                    // Compact opaque card surfaces still show a clear selection.
                    // Survives outer `.listRowBackground(Color.clear)` and LazyVStack.
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(DesignTokens.Colors.accent.opacity(0.85), lineWidth: 2)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            HiddenIndicatorNavigationLink(value: article) {
                label()
            }
        }
    }
}

/// List-row `NavigationLink`s without the system disclosure chevron
/// (DES-0003). iOS 26+ honours `navigationLinkIndicatorVisibility`; iOS 18.6
/// ignores it inside `List` rows, so there the invisible link sits behind
/// the label and the row stays tappable as a whole; an accessibility
/// representation gives VoiceOver one named link that navigates. Two concrete types
/// instead of one type-erased wrapper: no `AnyView` in long lists, and the
/// value keeps its type for `navigationDestination(for:)`.
struct HiddenIndicatorNavigationLink<Value: Hashable, Label: View>: View {
    let value: Value
    @ViewBuilder var label: () -> Label

    var body: some View {
        if #available(iOS 26.0, *) {
            NavigationLink(value: value) { label() }
                .buttonStyle(.plain)
                .navigationLinkIndicatorVisibility(.hidden)
        } else {
            label()
                .background {
                    NavigationLink(value: value) { Color.clear }
                        .opacity(0)
                }
                // VoiceOver: one link that carries the visible content and
                // navigates, instead of static content plus a hidden link.
                .accessibilityRepresentation {
                    NavigationLink(value: value) { label() }
                }
        }
    }
}

struct HiddenIndicatorDestinationLink<Destination: View, Label: View>: View {
    @ViewBuilder var destination: () -> Destination
    @ViewBuilder var label: () -> Label

    var body: some View {
        if #available(iOS 26.0, *) {
            NavigationLink(destination: destination) { label() }
                .buttonStyle(.plain)
                .navigationLinkIndicatorVisibility(.hidden)
        } else {
            label()
                .background {
                    NavigationLink(destination: destination) { Color.clear }
                        .opacity(0)
                }
                .accessibilityRepresentation {
                    NavigationLink(destination: destination) { label() }
                }
        }
    }
}
