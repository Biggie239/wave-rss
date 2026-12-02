import SwiftUI

// MARK: - ViewModifier for Scroll Direction Tracking (iOS 18+)

private enum ScrollDirection {
    case up
    case down
    case none
}

struct ScrollDirectionModifier: ViewModifier {
    @Binding var isTabBarVisible: Bool

    @State private var engine = TabBarAutoHideEngine()
    @State private var lastScrollDirection: ScrollDirection = .none
    @State private var idleShowTask: Task<Void, Never>?

    private let idleShowDelayNanoseconds: UInt64 = 220_000_000

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y
            } action: { oldValue, newValue in
                let delta = newValue - oldValue

                if delta < -engine.minimumDelta {
                    lastScrollDirection = .up
                    scheduleIdleShowIfNeeded()
                } else if delta > engine.minimumDelta {
                    lastScrollDirection = .down
                    cancelIdleShowTask()
                }

                let action = engine.nextAction(
                    oldOffset: oldValue,
                    newOffset: newValue,
                    autoHideEnabled: true,
                    isVisible: isTabBarVisible
                )

                switch action {
                case .show:
                    cancelIdleShowTask()
                    if !isTabBarVisible {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            isTabBarVisible = true
                        }
                    }
                case .hide:
                    if isTabBarVisible {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            isTabBarVisible = false
                        }
                    }
                case .none:
                    break
                }
            }
            .onDisappear {
                cancelIdleShowTask()
            }
    }

    private func scheduleIdleShowIfNeeded() {
        guard !isTabBarVisible else { return }

        cancelIdleShowTask()
        idleShowTask = Task {
            try? await Task.sleep(nanoseconds: idleShowDelayNanoseconds)
            guard !Task.isCancelled else { return }
            guard !isTabBarVisible, lastScrollDirection == .up else { return }
            await MainActor.run {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    isTabBarVisible = true
                }
            }
        }
    }

    private func cancelIdleShowTask() {
        idleShowTask?.cancel()
        idleShowTask = nil
    }
}

extension View {
    @ViewBuilder
    func trackScrollDirection(isTabBarVisible: Binding<Bool>) -> some View {
        if #available(iOS 26.0, *) {
            // iOS 26 uses native .tabBarMinimizeBehavior — no custom scroll tracking needed
            self
        } else {
            self.modifier(ScrollDirectionModifier(isTabBarVisible: isTabBarVisible))
        }
    }
}

// MARK: - Environment Key for Tab Bar Visibility

private struct TabBarVisibilityKey: EnvironmentKey {
    static let defaultValue: Binding<Bool> = .constant(true)
}

extension EnvironmentValues {
    var tabBarVisibility: Binding<Bool> {
        get { self[TabBarVisibilityKey.self] }
        set { self[TabBarVisibilityKey.self] = newValue }
    }
}
