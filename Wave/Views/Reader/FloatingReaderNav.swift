import SwiftUI

/// When `false`, reader chrome omits the back control (iPad three-column
/// detail — the article list stays visible). Default `true` keeps iPhone
/// and two-column push navigation unchanged (F-011).
private struct ReaderShowsBackButtonKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var readerShowsBackButton: Bool {
        get { self[ReaderShowsBackButtonKey.self] }
        set { self[ReaderShowsBackButtonKey.self] = newValue }
    }
}

/// Pure F-011 rule — mirrors the environment injection on iPad three-column detail.
enum ReaderBackChrome {
    static func showsBackButton(isIPadThreeColumnDetail: Bool) -> Bool {
        !isIPadThreeColumnDetail
    }
}

/// Glassmorphic floating navigation overlay shown over the reader hero.
/// Appears only when a hero image is rendered — when there is no hero, the
/// parent uses a standard `.toolbar` with the same actions instead.
struct FloatingReaderNav<MenuContent: View>: View {
    var showsBackButton: Bool = true
    let isBookmarked: Bool
    let isSummaryShown: Bool
    let onBack: () -> Void
    var onRevealList: (() -> Void)? = nil
    let onToggleBookmark: () -> Void
    let onToggleSummary: () -> Void
    @ViewBuilder let menuContent: () -> MenuContent

    var body: some View {
        DuoFoldChrome {
            HStack(spacing: 8) {
                leadingCluster
                Spacer(minLength: 0)
                trailingCluster
            }
        } primary: {
            leadingCluster
        } secondary: {
            trailingCluster
        }
        .padding(.horizontal, 16)
        // F-015: float over full-bleed hero — clear status bar / top insets.
        .waveInteractiveSafeAreaPadding([.top, .horizontal])
    }

    @ViewBuilder
    private var leadingCluster: some View {
        if showsBackButton {
            circleButton(systemName: "chevron.left", title: String(localized: "Zurück"), action: onBack)
        } else if let onRevealList {
            circleButton(systemName: "sidebar.left", title: String(localized: "Liste einblenden"), action: onRevealList)
        }
    }

    private var trailingCluster: some View {
        HStack(spacing: 8) {
            circleButton(
                systemName: isBookmarked ? "bookmark.fill" : "bookmark",
                title: isBookmarked
                    ? String(localized: "Von Später lesen entfernen")
                    : String(localized: "Für später speichern"),
                action: onToggleBookmark
            )

            circleButton(
                systemName: isSummaryShown ? "sparkles.rectangle.stack.fill" : "sparkles",
                title: isSummaryShown
                    ? String(localized: "Zusammenfassung ausblenden")
                    : String(localized: "Zusammenfassung anzeigen"),
                action: onToggleSummary
            )
            .accessibilityAddTraits(isSummaryShown ? .isSelected : [])

            Menu {
                menuContent()
            } label: {
                circleLabel(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .accessibilityLabel(String(localized: "Weitere Optionen"))
            .accessibilityShowsLargeContentViewer {
                Label(String(localized: "Weitere Optionen"), systemImage: "ellipsis")
            }
        }
    }

    // MARK: - Circular glass button

    /// `title` names the button for VoiceOver and for the Large Content
    /// Viewer, which stands in for the capped glyph at large text sizes.
    private func circleButton(systemName: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            circleLabel(systemName: systemName)
        }
        .buttonStyle(.plain)
        // HIG-konformes Touch Target: sichtbarer Glas-Kreis bleibt
        // bei 36pt (visuell schlanker), Hit-Area aber 44×44.
        // `contentShape` erweitert den Tap-Bereich, ohne den
        // gerenderten Kreis zu vergrößern.
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: systemName)
        }
    }

    private func circleLabel(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.body.weight(.semibold))
            // The circle is a fixed 36 pt: beyond xxxLarge the glyph grew
            // past it and became unreadable (B-043). Larger sizes are served
            // by the Large Content Viewer on each button instead.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(Color.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 36, height: 36)
            .background(
                Circle()
                    // ≥0.55 black over a light hero keeps white glyphs ≥4.5:1
                    // (0.35 only yields ~2.4:1 on white imagery).
                    .fill(Color.black.opacity(0.55))
                    .background(.ultraThinMaterial, in: Circle())
            )
            .overlay(
                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
            )
    }
}
