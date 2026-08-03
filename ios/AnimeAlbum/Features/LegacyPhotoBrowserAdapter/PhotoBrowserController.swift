@preconcurrency import JXPhotoBrowser
import CoreImage
import SwiftUI
import UIKit

enum ReviewPhotoBrowserItemTransitionStyle {
    case deletion
    case characterChange
}

@MainActor
final class ReviewPhotoBrowserController: JXPhotoBrowserViewController {
    static let pageSpacing: CGFloat = 10

    private enum ItemRemovalMotion {
        static let transitionDuration: TimeInterval = 0.3
        static let transitionPhase: Double = 0.5
        static let transitionFinalAlpha: CGFloat = 0
        static let incomingSlideDuration: TimeInterval = 0.23
        static let incomingSlideDampingRatio: CGFloat = 1
        static let incomingSlideStartProgress = 0.9
        static let deletionFinalScale: CGFloat = 0.3
        static let characterChangePreparationScale: CGFloat = 0.72
        static let characterChangeFinalScale: CGFloat = 0.3
        static let blurSigmaPixels = 64.0
        static let blurExpansionSigmaMultiple = 3.0
    }

    private static let blurContext = CIContext()

    weak var chromeOverlay: ReviewPhotoBrowserChromeOverlay?
    var onDismissProgress: ((CGFloat) -> Void)?
    var onDidDismiss: (() -> Void)?
    var transitionCropRect: ((Int) -> CGRect?)?
    var isZoomComparisonEnabled = false

    private lazy var dismissPan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
    private lazy var dismissGestureDelegate = ReviewDismissGestureDelegate(owner: self)
    private weak var draggedImageView: UIImageView?
    private var initialTouchPoint = CGPoint.zero
    private var initialImageCenter = CGPoint.zero
    private var clippingStates: [(UIView, Bool)] = []
    private var didNotifyDismiss = false
    private var isPerformingItemTransition = false
    private var isFollowingPageTransition = false
    private var pageTransitionDisplayLink: CADisplayLink?
    private var zoomComparisonViewport: ReviewPhotoBrowserZoomViewport?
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
        collectionView.panGestureRecognizer.addTarget(
            self,
            action: #selector(handlePagePan(_:))
        )
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        chromeOverlay?.setVisible(true, animated: true)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        finishPageTransitionTracking()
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

    func dismissViewer(
        animated: Bool? = nil,
        completion: (() -> Void)? = nil
    ) {
        chromeOverlay?.setVisible(false, animated: false)
        let shouldAnimate = animated ?? !UIAccessibility.isReduceMotionEnabled
        dismiss(animated: shouldAnimate) { [weak self] in
            self?.restoreInteractionState()
            self?.notifyDidDismiss()
            completion?()
        }
    }

    func performItemRemovalTransition(
        style: ReviewPhotoBrowserItemTransitionStyle,
        targetImage: UIImage?,
        updates: @escaping () -> Void,
        completion: @escaping () -> Void
    ) {
        guard !isPerformingItemTransition else { return }
        isPerformingItemTransition = true
        collectionView.isUserInteractionEnabled = false
        chromeOverlay?.isUserInteractionEnabled = false

        guard !UIAccessibility.isReduceMotionEnabled,
              let cell = visibleZoomImageCell(),
              let outgoingView = cell.imageView.snapshotView(
                afterScreenUpdates: false
              ) else {
            updates()
            finishItemRemovalTransition()
            completion()
            return
        }

        let transitionContainer = UIView(frame: view.bounds)
        transitionContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        transitionContainer.clipsToBounds = true
        transitionContainer.isUserInteractionEnabled = false

        let outgoingFrame = cell.imageView.convert(
            cell.imageView.bounds,
            to: view
        )
        outgoingView.frame = outgoingFrame

        let outgoingOpacityContainer = UIView(frame: transitionContainer.bounds)
        outgoingOpacityContainer.autoresizingMask = [
            .flexibleWidth,
            .flexibleHeight
        ]
        outgoingOpacityContainer.isUserInteractionEnabled = false
        transitionContainer.addSubview(outgoingOpacityContainer)

        let blurredView = makeBlurredImageView(
            for: cell.imageView,
            frame: outgoingFrame
        )
        blurredView?.alpha = 0
        outgoingOpacityContainer.addSubview(outgoingView)
        if let blurredView {
            outgoingOpacityContainer.addSubview(blurredView)
        }

        let incomingView = targetImage.map(makeIncomingImageView(for:))
        if let incomingView {
            incomingView.transform = CGAffineTransform(
                translationX: -view.bounds.width,
                y: 0
            )
            transitionContainer.addSubview(incomingView)
        }

        if let chromeOverlay {
            view.insertSubview(transitionContainer, belowSubview: chromeOverlay)
        } else {
            view.addSubview(transitionContainer)
        }
        collectionView.alpha = 0

        switch style {
        case .deletion:
            animateDeletion(
                outgoingOpacityContainer: outgoingOpacityContainer,
                outgoingView: outgoingView,
                blurredView: blurredView,
                incomingView: incomingView
            ) { [weak self] in
                self?.completeItemRemovalTransition(
                    transitionContainer: transitionContainer,
                    updates: updates,
                    completion: completion
                )
            }

        case .characterChange:
            animateCharacterChange(
                outgoingOpacityContainer: outgoingOpacityContainer,
                outgoingView: outgoingView,
                blurredView: blurredView,
                incomingView: incomingView
            ) { [weak self] in
                self?.completeItemRemovalTransition(
                    transitionContainer: transitionContainer,
                    updates: updates,
                    completion: completion
                )
            }
        }
    }

    func setItemActionInteractionEnabled(_ isEnabled: Bool) {
        collectionView.isUserInteractionEnabled = isEnabled
        chromeOverlay?.isUserInteractionEnabled = isEnabled && isChromeVisible
    }

    func prioritizeDismiss(over scrollView: UIScrollView) {
        scrollView.panGestureRecognizer.require(toFail: dismissPan)
    }

    func updateScrubberVisibility(
        for cell: ReviewPhotoBrowserCell,
        isZoomed: Bool
    ) {
        guard visibleZoomImageCell() === cell else { return }
        if isZoomComparisonEnabled,
           let viewport = cell.captureZoomViewport() {
            zoomComparisonViewport = viewport
        }
        chromeOverlay?.setScrubberVisible(
            isZoomComparisonEnabled || !isZoomed,
            animated: true
        )
    }

    func updateChromeContrast(for cell: ReviewPhotoBrowserCell) {
        guard visibleZoomImageCell() === cell else { return }
        chromeOverlay?.scheduleTitleContrastUpdate()
    }

    func prepareZoomComparison(for cell: ReviewPhotoBrowserCell) {
        guard isZoomComparisonEnabled, let zoomComparisonViewport else {
            return
        }
        cell.restoreZoomViewport(zoomComparisonViewport)
    }

    func selectScrubberItem(at index: Int) {
        prepareVisibleCellsForZoomComparison()
        scrollToPage(at: index, animated: false)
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

    @objc private func handlePagePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            prepareVisibleCellsForZoomComparison()
            pageTransitionDisplayLink?.invalidate()
            pageTransitionDisplayLink = nil
            isFollowingPageTransition = true
            updatePageTransitionProgress()

        case .changed:
            updatePageTransitionProgress()

        case .ended, .cancelled, .failed:
            guard isFollowingPageTransition else { return }
            updatePageTransitionProgress()
            startPageTransitionDisplayLink()

        default:
            break
        }
    }

    private func updatePageTransitionProgress() {
        guard isFollowingPageTransition else { return }
        let pageStride = collectionView.bounds.width
        let itemCount = delegate?.numberOfItems(in: self) ?? 0
        guard pageStride > 0, itemCount > 0 else { return }
        let position = min(
            max(collectionView.contentOffset.x / pageStride, 0),
            CGFloat(itemCount - 1)
        )
        chromeOverlay?.followPagePosition(position)
    }

    private func startPageTransitionDisplayLink() {
        guard pageTransitionDisplayLink == nil else { return }
        let displayLink = CADisplayLink(
            target: self,
            selector: #selector(updatePageTransitionAfterRelease(_:))
        )
        displayLink.add(to: .main, forMode: .common)
        pageTransitionDisplayLink = displayLink
    }

    @objc private func updatePageTransitionAfterRelease(
        _ displayLink: CADisplayLink
    ) {
        guard collectionView.isDragging || collectionView.isDecelerating else {
            finishPageTransitionTracking()
            return
        }
        updatePageTransitionProgress()
    }

    private func finishPageTransitionTracking() {
        pageTransitionDisplayLink?.invalidate()
        pageTransitionDisplayLink = nil
        guard isFollowingPageTransition else { return }
        isFollowingPageTransition = false
        chromeOverlay?.finishFollowingPageSwipe(at: pageIndex)
        if let cell = visibleZoomImageCell() as? ReviewPhotoBrowserCell {
            prepareZoomComparison(for: cell)
        }
    }

    private func prepareVisibleCellsForZoomComparison() {
        guard isZoomComparisonEnabled,
              let currentCell = visibleZoomImageCell()
                as? ReviewPhotoBrowserCell else {
            return
        }
        if let viewport = currentCell.captureZoomViewport() {
            zoomComparisonViewport = viewport
        }
        guard let zoomComparisonViewport else { return }
        collectionView.visibleCells
            .compactMap { $0 as? ReviewPhotoBrowserCell }
            .filter { $0 !== currentCell }
            .forEach { $0.restoreZoomViewport(zoomComparisonViewport) }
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

    private func makeIncomingImageView(for image: UIImage) -> UIImageView {
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.frame = aspectFitFrame(
            imageSize: image.size,
            container: view.bounds
        )
        return imageView
    }

    private func aspectFitFrame(
        imageSize: CGSize,
        container: CGRect
    ) -> CGRect {
        guard imageSize.width > 0,
              imageSize.height > 0,
              container.width > 0,
              container.height > 0 else {
            return .zero
        }
        let scale = min(
            container.width / imageSize.width,
            container.height / imageSize.height
        )
        let size = CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
        return CGRect(
            x: container.midX - size.width / 2,
            y: container.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    private func makeBlurredImageView(
        for sourceView: UIView,
        frame: CGRect
    ) -> UIImageView? {
        guard sourceView.bounds.width > 0,
              sourceView.bounds.height > 0 else { return nil }

        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = traitCollection.displayScale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(
            size: sourceView.bounds.size,
            format: format
        )
        let sourceImage = renderer.image { context in
            sourceView.layer.render(in: context.cgContext)
        }
        guard let inputImage = CIImage(image: sourceImage) else { return nil }

        let blurExpansionPixels = CGFloat(
            ItemRemovalMotion.blurSigmaPixels
                * ItemRemovalMotion.blurExpansionSigmaMultiple
        )
        let outputExtent = inputImage.extent.insetBy(
            dx: -blurExpansionPixels,
            dy: -blurExpansionPixels
        )
        let blurredImage = inputImage.applyingGaussianBlur(
            sigma: ItemRemovalMotion.blurSigmaPixels
        )
        guard let outputImage = Self.blurContext.createCGImage(
            blurredImage,
            from: outputExtent
        ) else { return nil }

        let image = UIImage(
            cgImage: outputImage,
            scale: sourceImage.scale,
            orientation: .up
        )
        let imageView = UIImageView(image: image)
        let blurExpansionPoints = blurExpansionPixels / sourceImage.scale
        imageView.frame = frame.insetBy(
            dx: -blurExpansionPoints,
            dy: -blurExpansionPoints
        )
        imageView.contentMode = .scaleToFill
        imageView.isUserInteractionEnabled = false
        return imageView
    }

    private func animateDeletion(
        outgoingOpacityContainer: UIView,
        outgoingView: UIView,
        blurredView: UIView?,
        incomingView: UIView?,
        completion: @escaping () -> Void
    ) {
        let duration = ItemRemovalMotion.transitionDuration
        let finalTransform = CGAffineTransform(
            scaleX: ItemRemovalMotion.deletionFinalScale,
            y: ItemRemovalMotion.deletionFinalScale
        )
        let scaleAnimator = UIViewPropertyAnimator(
            duration: duration,
            curve: .easeOut
        ) {
            outgoingView.transform = finalTransform
            blurredView?.transform = finalTransform
        }
        let opacityAnimator = UIViewPropertyAnimator(
            duration: duration,
            curve: .linear
        ) {
            outgoingOpacityContainer.alpha = ItemRemovalMotion.transitionFinalAlpha
        }
        let slideAnimator = incomingView.map { incomingView in
            let animator = UIViewPropertyAnimator(
                duration: ItemRemovalMotion.incomingSlideDuration,
                dampingRatio: ItemRemovalMotion.incomingSlideDampingRatio
            ) {
                incomingView.transform = .identity
            }
            animator.addCompletion { _ in completion() }
            return animator
        }
        let slideDelay = duration
            * ItemRemovalMotion.incomingSlideStartProgress
        let blurBlendAnimator = UIViewPropertyAnimator(
            duration: duration * ItemRemovalMotion.transitionPhase,
            curve: .linear
        ) {
            guard blurredView != nil else { return }
            outgoingView.alpha = ItemRemovalMotion.transitionFinalAlpha
            blurredView?.alpha = 1
        }
        if slideAnimator == nil {
            opacityAnimator.addCompletion { _ in completion() }
        }
        scaleAnimator.startAnimation()
        opacityAnimator.startAnimation()
        slideAnimator?.startAnimation(afterDelay: slideDelay)
        blurBlendAnimator.startAnimation()
    }

    private func animateCharacterChange(
        outgoingOpacityContainer: UIView,
        outgoingView: UIView,
        blurredView: UIView?,
        incomingView: UIView?,
        completion: @escaping () -> Void
    ) {
        let duration = ItemRemovalMotion.transitionDuration
        let preparationTransform = CGAffineTransform(
            scaleX: ItemRemovalMotion.characterChangePreparationScale,
            y: ItemRemovalMotion.characterChangePreparationScale
        )
        let upwardTransform = CGAffineTransform(
            translationX: 0,
            y: -(view.bounds.maxY + outgoingView.frame.maxY)
        ).scaledBy(
            x: ItemRemovalMotion.characterChangeFinalScale,
            y: ItemRemovalMotion.characterChangeFinalScale
        )
        let phaseDuration = duration * ItemRemovalMotion.transitionPhase
        let opacityAnimator = UIViewPropertyAnimator(
            duration: duration,
            curve: .linear
        ) {
            outgoingOpacityContainer.alpha = ItemRemovalMotion.transitionFinalAlpha
        }
        let blurBlendAnimator = UIViewPropertyAnimator(
            duration: phaseDuration,
            curve: .linear
        ) {
            guard blurredView != nil else { return }
            outgoingView.alpha = ItemRemovalMotion.transitionFinalAlpha
            blurredView?.alpha = 1
        }
        let incomingSlideAnimator = incomingView.map { incomingView in
            let animator = UIViewPropertyAnimator(
                duration: ItemRemovalMotion.incomingSlideDuration,
                dampingRatio: ItemRemovalMotion.incomingSlideDampingRatio
            ) {
                incomingView.transform = .identity
            }
            animator.addCompletion { _ in completion() }
            return animator
        }
        let incomingSlideDelay = duration
            * ItemRemovalMotion.incomingSlideStartProgress
        let preparationAnimator = UIViewPropertyAnimator(
            duration: phaseDuration,
            curve: .easeInOut
        ) {
            outgoingView.transform = preparationTransform
            blurredView?.transform = preparationTransform
        }
        preparationAnimator.addCompletion { position in
            guard position == .end else {
                opacityAnimator.stopAnimation(true)
                blurBlendAnimator.stopAnimation(true)
                incomingSlideAnimator?.stopAnimation(true)
                completion()
                return
            }

            let removalAnimator = UIViewPropertyAnimator(
                duration: phaseDuration,
                timingParameters: Self.makeOutgoingRemovalTimingParameters()
            )
            removalAnimator.addAnimations {
                outgoingView.transform = upwardTransform
                blurredView?.transform = upwardTransform
            }
            if incomingSlideAnimator == nil {
                removalAnimator.addCompletion { _ in completion() }
            }
            removalAnimator.startAnimation()
        }
        opacityAnimator.startAnimation()
        blurBlendAnimator.startAnimation()
        incomingSlideAnimator?.startAnimation(afterDelay: incomingSlideDelay)
        preparationAnimator.startAnimation()
    }

    private static func makeOutgoingRemovalTimingParameters() -> UICubicTimingParameters {
        UICubicTimingParameters(
            controlPoint1: CGPoint(x: 0.75, y: 0),
            controlPoint2: CGPoint(x: 0.95, y: 0.35)
        )
    }

    private func completeItemRemovalTransition(
        transitionContainer: UIView,
        updates: () -> Void,
        completion: () -> Void
    ) {
        updates()
        collectionView.layoutIfNeeded()
        collectionView.alpha = 1
        transitionContainer.removeFromSuperview()
        finishItemRemovalTransition()
        completion()
    }

    private func finishItemRemovalTransition() {
        isPerformingItemTransition = false
        setItemActionInteractionEnabled(true)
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
