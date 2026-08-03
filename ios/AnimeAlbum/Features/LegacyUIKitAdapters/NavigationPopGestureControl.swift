import SwiftUI
import UIKit

struct NavigationPopGestureControl: UIViewControllerRepresentable {
    let isDisabled: Bool

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.setDisabled(isDisabled)
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restoreGesture()
    }

    @MainActor
    final class Controller: UIViewController {
        private weak var controlledGesture: UIGestureRecognizer?
        private var originalIsEnabled: Bool?
        private var shouldDisable = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyState()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restoreGesture()
        }

        func setDisabled(_ isDisabled: Bool) {
            shouldDisable = isDisabled
            if isDisabled {
                applyState()
            } else {
                restoreGesture()
            }
        }

        func restoreGesture() {
            if let originalIsEnabled {
                controlledGesture?.isEnabled = originalIsEnabled
            }
            controlledGesture = nil
            originalIsEnabled = nil
        }

        private func applyState() {
            guard shouldDisable,
                  let gesture = navigationController?.interactivePopGestureRecognizer else {
                return
            }
            if controlledGesture !== gesture {
                restoreGesture()
                controlledGesture = gesture
                originalIsEnabled = gesture.isEnabled
            }
            gesture.isEnabled = false
        }
    }
}


