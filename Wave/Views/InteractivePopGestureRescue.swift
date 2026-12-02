import SwiftUI
import UIKit

/// Re-enables the system left-edge swipe-back gesture inside views that
/// hide the navigation bar (e.g. `ReaderView` when it shows a hero
/// header). UIKit ships the `interactivePopGestureRecognizer` together
/// with the navigation bar — calling `.toolbar(.hidden, for:
/// .navigationBar)` removes both, so users can no longer swipe back.
///
/// Drop in as a zero-size background:
/// ```swift
/// .background(InteractivePopGestureRescue())
/// ```
///
/// Walks up to the host's `UINavigationController` once on appear,
/// installs a delegate that allows the gesture exactly when there's
/// something on the back stack to pop. Without the delegate, UIKit's
/// default behaviour suppresses the gesture whenever the nav bar is
/// hidden.
struct InteractivePopGestureRescue: UIViewControllerRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        InteractivePopGestureRescueController(coordinator: context.coordinator)
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var navigationController: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            // Only allow the swipe when there's a previous screen to pop.
            // Without this guard, swiping on the root view triggers a
            // confused half-pop that breaks subsequent navigation.
            guard let nav = navigationController else { return false }
            return nav.viewControllers.count > 1
        }
    }
}

private final class InteractivePopGestureRescueController: UIViewController {
    private let coordinator: InteractivePopGestureRescue.Coordinator

    init(coordinator: InteractivePopGestureRescue.Coordinator) {
        self.coordinator = coordinator
        super.init(nibName: nil, bundle: nil)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        attachToNavigationController()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // didMove fires before the nav controller is fully wired in some
        // SwiftUI host configurations; re-attach on appear as a backstop.
        attachToNavigationController()
    }

    private func attachToNavigationController() {
        guard let nav = navigationController,
              let recognizer = nav.interactivePopGestureRecognizer else {
            return
        }
        coordinator.navigationController = nav
        recognizer.delegate = coordinator
        recognizer.isEnabled = true
    }
}
