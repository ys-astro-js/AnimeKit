import SwiftUI
import UIKit

struct HorizontalPhotoSelectionInteraction: UIViewRepresentable {
    let isEnabled: Bool
    let canBegin: (CGPoint) -> Bool
    let onBegan: (CGPoint) -> Void
    let onChanged: (CGPoint) -> Void
    let onEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.isUserInteractionEnabled = false
        view.onDidMoveToWindow = { [weak coordinator = context.coordinator] view in
            coordinator?.attach(toEnclosingScrollViewFrom: view)
        }
        return view
    }

    func updateUIView(_ view: AttachmentView, context: Context) {
        context.coordinator.update(parent: self)
        context.coordinator.attach(toEnclosingScrollViewFrom: view)
    }

    static func dismantleUIView(_ view: AttachmentView, coordinator: Coordinator) {
        view.onDidMoveToWindow = nil
        coordinator.detach()
    }

    final class AttachmentView: UIView {
        var onDidMoveToWindow: ((UIView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onDidMoveToWindow?(self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private static let autoScrollEdgeHeight: CGFloat = 72
        private static let minimumAutoScrollSpeed: CGFloat = 48
        private static let maximumAutoScrollSpeed: CGFloat = 360

        private var parent: HorizontalPhotoSelectionInteraction
        private weak var scrollView: UIScrollView?
        private var displayLink: CADisplayLink?
        private var lastWindowLocation: CGPoint?
        private lazy var selectionPan: UIPanGestureRecognizer = {
            let gesture = UIPanGestureRecognizer(
                target: self,
                action: #selector(handleSelectionPan(_:))
            )
            gesture.delegate = self
            gesture.maximumNumberOfTouches = 1
            gesture.cancelsTouchesInView = true
            return gesture
        }()

        init(parent: HorizontalPhotoSelectionInteraction) {
            self.parent = parent
        }

        func update(parent: HorizontalPhotoSelectionInteraction) {
            self.parent = parent
            if selectionPan.isEnabled != parent.isEnabled {
                selectionPan.isEnabled = parent.isEnabled
            }
            if !parent.isEnabled {
                stopAutoScroll()
            }
        }

        func attach(toEnclosingScrollViewFrom view: UIView) {
            guard view.window != nil else { return }

            var ancestor = view.superview
            while let current = ancestor, !(current is UIScrollView) {
                ancestor = current.superview
            }
            guard let scrollView = ancestor as? UIScrollView,
                  self.scrollView !== scrollView else { return }

            detach()
            self.scrollView = scrollView
            scrollView.addGestureRecognizer(selectionPan)
            scrollView.panGestureRecognizer.require(toFail: selectionPan)
            selectionPan.isEnabled = parent.isEnabled
        }

        func detach() {
            stopAutoScroll()
            selectionPan.view?.removeGestureRecognizer(selectionPan)
            scrollView = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled,
                  gestureRecognizer === selectionPan,
                  let scrollView,
                  let window = scrollView.window else { return false }

            let velocity = selectionPan.velocity(in: scrollView)
            let location = selectionPan.location(in: window)
            return abs(velocity.x) > abs(velocity.y)
                && parent.canBegin(location)
        }

        @objc private func handleSelectionPan(_ gesture: UIPanGestureRecognizer) {
            guard let window = gesture.view?.window else { return }
            let location = gesture.location(in: window)

            switch gesture.state {
            case .began:
                lastWindowLocation = location
                parent.onBegan(location)
                startAutoScroll()

            case .changed:
                lastWindowLocation = location
                parent.onChanged(location)

            case .ended, .cancelled, .failed:
                stopAutoScroll()
                parent.onEnded()

            default:
                break
            }
        }

        private func startAutoScroll() {
            guard displayLink == nil else { return }
            let displayLink = CADisplayLink(
                target: self,
                selector: #selector(handleAutoScrollFrame(_:))
            )
            displayLink.add(to: .main, forMode: .common)
            self.displayLink = displayLink
        }

        private func stopAutoScroll() {
            displayLink?.invalidate()
            displayLink = nil
            lastWindowLocation = nil
        }

        @objc private func handleAutoScrollFrame(_ displayLink: CADisplayLink) {
            guard parent.isEnabled,
                  let scrollView,
                  let window = scrollView.window,
                  let location = lastWindowLocation else { return }

            let visibleFrame = scrollView.convert(scrollView.bounds, to: window)
            let topDepth = max(
                0,
                visibleFrame.minY + Self.autoScrollEdgeHeight - location.y
            )
            let bottomDepth = max(
                0,
                location.y - (visibleFrame.maxY - Self.autoScrollEdgeHeight)
            )
            guard topDepth > 0 || bottomDepth > 0 else { return }

            let direction: CGFloat = bottomDepth > topDepth ? 1 : -1
            let depth = min(max(topDepth, bottomDepth), Self.autoScrollEdgeHeight)
            let progress = depth / Self.autoScrollEdgeHeight
            let speed = Self.minimumAutoScrollSpeed
                + (Self.maximumAutoScrollSpeed - Self.minimumAutoScrollSpeed) * progress
            let duration = max(displayLink.targetTimestamp - displayLink.timestamp, 1 / 120)
            let proposedOffset = scrollView.contentOffset.y + direction * speed * duration
            let minimumOffset = -scrollView.adjustedContentInset.top
            let maximumOffset = max(
                minimumOffset,
                scrollView.contentSize.height
                    - scrollView.bounds.height
                    + scrollView.adjustedContentInset.bottom
            )
            let clampedOffset = min(max(proposedOffset, minimumOffset), maximumOffset)
            guard clampedOffset != scrollView.contentOffset.y else { return }

            scrollView.setContentOffset(
                CGPoint(x: scrollView.contentOffset.x, y: clampedOffset),
                animated: false
            )
            DispatchQueue.main.async { [weak self] in
                guard let self, let location = self.lastWindowLocation else { return }
                self.parent.onChanged(location)
            }
        }
    }
}
