@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

@MainActor
final class ReviewPhotoBrowserController: JXPhotoBrowserViewController {
    weak var chromeOverlay: ReviewPhotoBrowserChromeOverlay?
    var onDismissProgress: ((CGFloat) -> Void)?
    var onDidDismiss: (() -> Void)?
    var transitionCropRect: ((Int) -> CGRect?)?

    private lazy var dismissPan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
    private lazy var dismissGestureDelegate = ReviewDismissGestureDelegate(owner: self)
    private weak var draggedImageView: UIImageView?
    private var initialTouchPoint = CGPoint.zero
    private var initialImageCenter = CGPoint.zero
    private var clippingStates: [(UIView, Bool)] = []
    private var didNotifyDismiss = false
    private(set) var isChromeVisible = true

    override var prefersStatusBarHidden: Bool {
        !isChromeVisible
    }

    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation {
        .fade
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        dismissPan.delegate = dismissGestureDelegate
        view.addGestureRecognizer(dismissPan)
        collectionView.panGestureRecognizer.require(toFail: dismissPan)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        chromeOverlay?.setVisible(true, animated: true)
    }

    override func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        ReviewPhotoPresentAnimator()
    }

    override func animationController(
        forDismissed dismissed: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        ReviewPhotoDismissAnimator()
    }

    func dismissViewer(completion: (() -> Void)? = nil) {
        chromeOverlay?.setVisible(false, animated: false)
        dismiss(animated: !UIAccessibility.isReduceMotionEnabled) { [weak self] in
            self?.restoreInteractionState()
            self?.notifyDidDismiss()
            completion?()
        }
    }

    func prioritizeDismiss(over scrollView: UIScrollView) {
        scrollView.panGestureRecognizer.require(toFail: dismissPan)
    }

    func toggleChromeVisibility() {
        isChromeVisible.toggle()
        chromeOverlay?.setVisible(isChromeVisible, animated: true)
        collectionView.visibleCells
            .compactMap { $0 as? ReviewPhotoBrowserCell }
            .forEach {
                $0.setAnnotationsVisible(isChromeVisible, animated: true)
            }

        guard !UIAccessibility.isReduceMotionEnabled else {
            setNeedsStatusBarAppearanceUpdate()
            return
        }
        UIView.animate(withDuration: 0.2) {
            self.setNeedsStatusBarAppearanceUpdate()
        }
    }

    @objc private func handleDismissPan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard let cell = visibleCell(),
                  let imageView = cell.transitionImageView,
                  let container = imageView.superview else { return }
            draggedImageView = imageView
            initialTouchPoint = gesture.location(in: container)
            initialImageCenter = imageView.center
            collectionView.isScrollEnabled = false
            if let cell = cell as? JXZoomImageCell {
                cell.scrollView.isScrollEnabled = false
            }
            disableClipping(from: imageView)
            delegate?.photoBrowser(self, setThumbnailHidden: true, at: pageIndex)

        case .changed:
            guard let imageView = draggedImageView else { return }
            let translation = gesture.translation(in: view)
            let progress = max(0, translation.y / max(view.bounds.height, 1))
            let scale = max(0.55, 1 - progress)
            let vector = CGPoint(
                x: initialTouchPoint.x - initialImageCenter.x,
                y: initialTouchPoint.y - initialImageCenter.y
            )
            let adjustment = CGPoint(
                x: vector.x * (1 - scale),
                y: vector.y * (1 - scale)
            )
            imageView.transform = CGAffineTransform(
                translationX: translation.x + adjustment.x,
                y: translation.y + adjustment.y
            ).scaledBy(x: scale, y: scale)

            let fadeProgress = min(1, progress * 3.2)
            view.backgroundColor = UIColor.systemBackground.withAlphaComponent(
                1 - fadeProgress
            )
            onDismissProgress?(fadeProgress)

        case .ended:
            let translation = gesture.translation(in: view)
            let velocity = gesture.velocity(in: view)
            if translation.y > 36 || velocity.y > 280 {
                dismissViewer()
            } else {
                cancelDismissInteraction()
            }

        case .cancelled, .failed:
            cancelDismissInteraction()

        default:
            break
        }
    }

    private func cancelDismissInteraction() {
        let imageView = draggedImageView
        guard !UIAccessibility.isReduceMotionEnabled else {
            imageView?.transform = .identity
            view.backgroundColor = .systemBackground
            onDismissProgress?(0)
            restoreInteractionState()
            return
        }
        UIView.animate(
            withDuration: 0.26,
            delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]
        ) { [weak self] in
            imageView?.transform = .identity
            self?.view.backgroundColor = .systemBackground
            self?.onDismissProgress?(0)
        } completion: { [weak self] _ in
            self?.restoreInteractionState()
        }
    }

    private func disableClipping(from imageView: UIView) {
        clippingStates.removeAll()
        var current: UIView? = imageView.superview
        while let view = current, view !== self.view {
            clippingStates.append((view, view.clipsToBounds))
            view.clipsToBounds = false
            current = view.superview
        }
    }

    private func restoreInteractionState() {
        draggedImageView?.transform = .identity
        draggedImageView = nil
        clippingStates.forEach { $0.0.clipsToBounds = $0.1 }
        clippingStates.removeAll()
        collectionView.isScrollEnabled = true
        visibleZoomImageCell()?.scrollView.isScrollEnabled = true
        view.backgroundColor = .systemBackground
        onDismissProgress?(0)
    }

    private func notifyDidDismiss() {
        guard !didNotifyDismiss else { return }
        didNotifyDismiss = true
        onDidDismiss?()
    }

    func canBeginDismiss(using gestureRecognizer: UIPanGestureRecognizer) -> Bool {
        guard !UIAccessibility.isReduceMotionEnabled,
              gestureRecognizer === dismissPan,
              let cell = visibleZoomImageCell() else { return false }
        let velocity = dismissPan.velocity(in: view)
        let isAtMinimumZoom = cell.scrollView.zoomScale <= cell.scrollView.minimumZoomScale + 0.01
        return velocity.y > 0
            && abs(velocity.y) > abs(velocity.x)
            && isAtMinimumZoom
    }
}

@MainActor
final class ReviewDismissGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var owner: ReviewPhotoBrowserController?

    init(owner: ReviewPhotoBrowserController) {
        self.owner = owner
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
        return owner?.canBeginDismiss(using: pan) == true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}
