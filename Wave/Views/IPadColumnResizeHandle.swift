import SwiftUI

/// Preferred iPad `NavigationSplitView` column widths (F-010).
/// Native split views do not expose user-draggable dividers on iPad — Wave
/// persists ideal widths locally and exposes visible resize grips instead.
enum IPadColumnWidthPreferences {
    /// Wide enough for feed favicon + title + unread count without clipping.
    static let sidebarMin: Double = 240
    static let sidebarIdealDefault: Double = 280
    static let sidebarMax: Double = 380

    /// Wide enough for Ungelesen/Alle segmented control + compact list rows (F-017).
    static let contentMin: Double = 380
    static let contentIdealDefault: Double = 420
    static let contentMax: Double = 560

    static var sidebarRange: ClosedRange<Double> { sidebarMin...sidebarMax }
    static var contentRange: ClosedRange<Double> { contentMin...contentMax }

    static func clampSidebar(_ width: Double) -> Double {
        clamp(width, to: sidebarRange, fallback: sidebarIdealDefault)
    }

    static func clampContent(_ width: Double) -> Double {
        clamp(width, to: contentRange, fallback: contentIdealDefault)
    }

    /// Shared clamp with finite guard — non-finite values fall back to `fallback`.
    static func clamp(_ width: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard width.isFinite else { return fallback }
        return min(max(width, range.lowerBound), range.upperBound)
    }
}

/// Draggable grip on a column’s trailing edge.
/// Updates `liveWidth` during the gesture; calls `onCommit` once on end
/// (and after VoiceOver adjust) so `@AppStorage` is not written every pixel.
struct IPadColumnResizeHandle: View {
    @Binding var liveWidth: Double
    let range: ClosedRange<Double>
    let accessibilityName: LocalizedStringResource
    let onCommit: (Double) -> Void

    @State private var dragStartWidth: Double?

    private let hitWidth: CGFloat = 44
    private let gripWidth: CGFloat = 5
    private let gripHeight: CGFloat = 44
    private let step: Double = 12

    var body: some View {
        ZStack {
            Color.clear
                .frame(width: hitWidth)
                .contentShape(Rectangle())

            Capsule()
                .fill(Color.primary.opacity(0.35))
                .frame(width: gripWidth, height: gripHeight)
                .accessibilityHidden(true)
        }
        // Limit vertical hit to the grip band so trailing list rows stay tappable.
        .frame(height: 120)
        .frame(maxHeight: .infinity, alignment: .center)
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragStartWidth == nil {
                        dragStartWidth = liveWidth
                    }
                    let start = dragStartWidth ?? liveWidth
                    liveWidth = IPadColumnWidthPreferences.clamp(
                        start + value.translation.width,
                        to: range,
                        fallback: start
                    )
                }
                .onEnded { _ in
                    dragStartWidth = nil
                    onCommit(liveWidth)
                }
        )
        #if os(macOS)
        .pointerStyle(.columnResize)
        #endif
        .accessibilityElement()
        .accessibilityLabel(Text(accessibilityName))
        .accessibilityValue(Text("\(Int(liveWidth.rounded())) pt"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                liveWidth = min(liveWidth + step, range.upperBound)
            case .decrement:
                liveWidth = max(liveWidth - step, range.lowerBound)
            @unknown default:
                break
            }
            onCommit(liveWidth)
        }
        .accessibilityHint(Text(String(localized: "Ziehen oder mit den Anpassungsgesten die Spaltenbreite ändern.")))
    }
}

extension View {
    /// Trailing resize grip: live layout via `liveWidth`, persist via `onCommit`.
    func iPadColumnResizeHandle(
        liveWidth: Binding<Double>,
        range: ClosedRange<Double>,
        accessibilityName: LocalizedStringResource,
        onCommit: @escaping (Double) -> Void
    ) -> some View {
        overlay(alignment: .trailing) {
            IPadColumnResizeHandle(
                liveWidth: liveWidth,
                range: range,
                accessibilityName: accessibilityName,
                onCommit: onCommit
            )
            // Sit on the divider, half outside the column for easier grabbing.
            .offset(x: 22)
        }
    }
}
