@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

struct PhotoBrowserItem: Identifiable {
    let id: UUID
    let assetIdentifier: String
    let title: String
    let actionIDs: Set<UUID>
    let annotationHeads: [HeadDetection]
    let transitionCropRect: CGRect?
}

struct PhotoBrowserRequest: Identifiable {
    let id = UUID()
    let items: [PhotoBrowserItem]
    let initialItemID: UUID
    let initialImage: UIImage?

    init(
        items: [PhotoBrowserItem],
        initialItemID: UUID,
        initialImage: UIImage? = nil
    ) {
        self.items = items
        self.initialItemID = initialItemID
        self.initialImage = initialImage
    }

    init(
        heads: [HeadDetection],
        initialHeadID: UUID,
        initialImage: UIImage? = nil,
        title: (HeadDetection) -> String,
        actionIDs: (HeadDetection) -> Set<UUID> = { [$0.id] },
        transitionCropRect: (HeadDetection) -> CGRect? = { _ in nil }
    ) {
        items = heads.map { head in
            PhotoBrowserItem(
                id: head.id,
                assetIdentifier: head.assetIdentifier,
                title: title(head),
                actionIDs: actionIDs(head),
                annotationHeads: [head],
                transitionCropRect: transitionCropRect(head)
            )
        }
        initialItemID = initialHeadID
        self.initialImage = initialImage
    }
}

@MainActor
private final class WeakSourceView {
    weak var view: UIView?

    init(_ view: UIView) {
        self.view = view
    }
}

@MainActor
private final class PhotoBrowserSourceRegistry {
    static let shared = PhotoBrowserSourceRegistry()
    private var sources: [UUID: WeakSourceView] = [:]

    func register(_ view: UIView, for id: UUID) {
        sources = sources.filter { $0.value.view != nil }
        sources[id] = WeakSourceView(view)
    }

    func unregister(_ view: UIView, for id: UUID) {
        guard sources[id]?.view === view else { return }
        sources.removeValue(forKey: id)
    }

    func source(for id: UUID) -> UIView? {
        guard let view = sources[id]?.view, view.window != nil else { return nil }
        return view
    }
}

@MainActor
private final class PhotoBrowserSourceImageView: UIImageView {
    var sourceID: UUID?
    override var intrinsicContentSize: CGSize { .zero }
}

@MainActor
struct PhotoBrowserThumbnailSource: UIViewRepresentable {
    let id: UUID
    let image: UIImage?
    let cornerRadius: CGFloat

    func makeUIView(context: Context) -> UIImageView {
        let imageView = PhotoBrowserSourceImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isUserInteractionEnabled = false
        imageView.layer.cornerCurve = .continuous
        imageView.sourceID = id
        PhotoBrowserSourceRegistry.shared.register(imageView, for: id)
        return imageView
    }

    func updateUIView(_ imageView: UIImageView, context: Context) {
        if let sourceView = imageView as? PhotoBrowserSourceImageView,
           let previousID = sourceView.sourceID,
           previousID != id {
            PhotoBrowserSourceRegistry.shared.unregister(sourceView, for: previousID)
            sourceView.sourceID = id
        }
        imageView.image = image
        imageView.layer.cornerRadius = cornerRadius
        PhotoBrowserSourceRegistry.shared.register(imageView, for: id)
    }

    static func dismantleUIView(_ imageView: UIImageView, coordinator: ()) {
        guard let sourceView = imageView as? PhotoBrowserSourceImageView,
              let id = sourceView.sourceID else { return }
        PhotoBrowserSourceRegistry.shared.unregister(sourceView, for: id)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: UIImageView,
        context: Context
    ) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else {
            return .zero
        }
        return CGSize(width: width, height: height)
    }
}

@MainActor
struct PhotoBrowserPresentationHost: UIViewControllerRepresentable {
    let photos: any PhotoLibraryService
    @Binding var request: PhotoBrowserRequest?
    let onPerformAction: (Set<UUID>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> PresentationAnchorController {
        let controller = PresentationAnchorController()
        controller.onReady = { [weak coordinator = context.coordinator, weak controller] in
            guard let controller else { return }
            coordinator?.presentIfNeeded(from: controller)
        }
        return controller
    }

    func updateUIViewController(
        _ controller: PresentationAnchorController,
        context: Context
    ) {
        context.coordinator.parent = self
        context.coordinator.presentIfNeeded(from: controller)
    }

    @MainActor
    final class Coordinator {
        var parent: PhotoBrowserPresentationHost
        private var presenter: ReviewPhotoBrowserPresenter?
        private var presentedRequestID: UUID?

        init(parent: PhotoBrowserPresentationHost) {
            self.parent = parent
        }

        func presentIfNeeded(from controller: UIViewController) {
            guard let request = parent.request,
                  presentedRequestID != request.id,
                  controller.viewIfLoaded?.window != nil,
                  controller.presentedViewController == nil else { return }

            presentedRequestID = request.id
            let presenter = ReviewPhotoBrowserPresenter(
                photos: parent.photos,
                request: request,
                onPerformAction: parent.onPerformAction
            ) { [weak self] in
                guard let self else { return }
                self.presenter = nil
                self.presentedRequestID = nil
                self.parent.request = nil
            }
            self.presenter = presenter
            presenter.present(from: controller)
        }
    }
}

@MainActor
final class PresentationAnchorController: UIViewController {
    var onReady: (() -> Void)?

    override func loadView() {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        self.view = view
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onReady?()
    }
}

@MainActor
private final class ReviewPhotoBrowserPresenter: NSObject, @preconcurrency JXPhotoBrowserDelegate {
    private let photos: any PhotoLibraryService
    private let request: PhotoBrowserRequest
    private let items: [PhotoBrowserItem]
    private let initialIndex: Int
    private let onPerformAction: (Set<UUID>) -> Void
    private let onDismiss: () -> Void
    private weak var browser: ReviewPhotoBrowserController?

    init(
        photos: any PhotoLibraryService,
        request: PhotoBrowserRequest,
        onPerformAction: @escaping (Set<UUID>) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.photos = photos
        self.request = request
        items = request.items
        initialIndex = items.firstIndex { $0.id == request.initialItemID } ?? 0
        self.onPerformAction = onPerformAction
        self.onDismiss = onDismiss
    }

    func present(from viewController: UIViewController) {
        guard !items.isEmpty else {
            onDismiss()
            return
        }

        let browser = ReviewPhotoBrowserController()
        browser.delegate = self
        browser.initialIndex = initialIndex
        browser.transitionType = .zoom
        browser.isLoopingEnabled = false
        browser.itemSpacing = 0
        browser.isDismissGestureEnabled = false
        browser.transitionCropRect = { [items] index in
            guard items.indices.contains(index) else { return nil }
            return items[index].transitionCropRect
        }
        browser.onDismissProgress = { [weak browser] progress in
            browser?.chromeOverlay?.setDismissProgress(progress)
        }
        browser.onDidDismiss = onDismiss
        browser.register(
            ReviewPhotoBrowserCell.self,
            forReuseIdentifier: ReviewPhotoBrowserCell.reviewReuseIdentifier
        )

        let chrome = ReviewPhotoBrowserChromeOverlay(
            labels: items.map(\.title),
            onClose: { [weak browser] in browser?.dismissViewer() },
            onChange: { [weak self, weak browser] in
                guard let self, let browser else { return }
                guard self.items.indices.contains(browser.pageIndex) else { return }
                let actionIDs = self.items[browser.pageIndex].actionIDs
                browser.dismissViewer { self.onPerformAction(actionIDs) }
            }
        )
        browser.chromeOverlay = chrome
        browser.addOverlay(chrome)
        self.browser = browser
        browser.present(from: viewController)
    }

    func numberOfItems(in browser: JXPhotoBrowserViewController) -> Int {
        items.count
    }

    func photoBrowser(
        _ browser: JXPhotoBrowserViewController,
        cellForItemAt index: Int,
        at indexPath: IndexPath
    ) -> JXPhotoBrowserAnyCell {
        browser.dequeueReusableCell(
            withReuseIdentifier: ReviewPhotoBrowserCell.reviewReuseIdentifier,
            for: indexPath
        )
    }

    func photoBrowser(
        _ browser: JXPhotoBrowserViewController,
        willDisplay cell: JXPhotoBrowserAnyCell,
        at index: Int
    ) {
        guard items.indices.contains(index),
              let cell = cell as? ReviewPhotoBrowserCell else { return }
        let item = items[index]
        cell.configure(
            heads: item.annotationHeads,
            label: item.title,
            onChange: { [weak self, weak browser] in
                guard let self, let browser = browser as? ReviewPhotoBrowserController else { return }
                browser.dismissViewer { self.onPerformAction(item.actionIDs) }
            }
        )
        (browser as? ReviewPhotoBrowserController)?.prioritizeDismiss(
            over: cell.scrollView
        )
        cell.imageView.image = item.id == request.initialItemID
            ? request.initialImage
            : nil
        cell.loadTask = Task { [weak cell, photos] in
            let image = await photos.thumbnail(
                for: item.assetIdentifier,
                size: CGSize(width: 1_600, height: 1_600)
            )
            guard !Task.isCancelled, let image else { return }
            cell?.imageView.image = image
            cell?.setNeedsLayout()
        }
    }

    func photoBrowser(
        _ browser: JXPhotoBrowserViewController,
        didEndDisplaying cell: JXPhotoBrowserAnyCell,
        at index: Int
    ) {
        (cell as? ReviewPhotoBrowserCell)?.loadTask?.cancel()
    }

    func photoBrowser(
        _ browser: JXPhotoBrowserViewController,
        thumbnailViewAt index: Int
    ) -> UIView? {
        guard items.indices.contains(index) else { return nil }
        return PhotoBrowserSourceRegistry.shared.source(for: items[index].id)
    }

    func photoBrowser(
        _ browser: JXPhotoBrowserViewController,
        setThumbnailHidden hidden: Bool,
        at index: Int
    ) {
        guard items.indices.contains(index) else { return }
        PhotoBrowserSourceRegistry.shared.source(for: items[index].id)?.isHidden = hidden
    }
}

@MainActor
private final class ReviewPhotoBrowserController: JXPhotoBrowserViewController {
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

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        dismissPan.delegate = dismissGestureDelegate
        view.addGestureRecognizer(dismissPan)
        collectionView.panGestureRecognizer.require(toFail: dismissPan)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        chromeOverlay?.show(animated: true)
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
        chromeOverlay?.show(animated: false)
        dismiss(animated: true) { [weak self] in
            self?.restoreInteractionState()
            self?.notifyDidDismiss()
            completion?()
        }
    }

    func prioritizeDismiss(over scrollView: UIScrollView) {
        scrollView.panGestureRecognizer.require(toFail: dismissPan)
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
        guard gestureRecognizer === dismissPan,
              let cell = visibleZoomImageCell() else { return false }
        let velocity = dismissPan.velocity(in: view)
        let isAtMinimumZoom = cell.scrollView.zoomScale <= cell.scrollView.minimumZoomScale + 0.01
        return velocity.y > 0
            && abs(velocity.y) > abs(velocity.x)
            && isAtMinimumZoom
    }
}

@MainActor
private final class ReviewDismissGestureDelegate: NSObject, UIGestureRecognizerDelegate {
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

@MainActor
private enum ReviewPhotoTransitionAnimation {
    static let duration: TimeInterval = 0.38

    static func animator() -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(
            duration: duration,
            timingParameters: UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.2, y: 0),
                controlPoint2: CGPoint(x: 0, y: 1)
            )
        )
    }

    static func normalizedCropRect(_ rect: CGRect?) -> CGRect {
        guard let rect else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return rect.standardized.intersection(
            CGRect(x: 0, y: 0, width: 1, height: 1)
        )
    }

    static func zoomView(
        image: UIImage,
        frame: CGRect,
        cropRect: CGRect,
        cornerRadius: CGFloat
    ) -> UIImageView {
        let imageView = UIImageView(image: image)
        imageView.frame = frame
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = cornerRadius
        imageView.layer.contentsRect = cropRect
        return imageView
    }
}

@MainActor
private final class ReviewPhotoPresentAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    func transitionDuration(
        using transitionContext: UIViewControllerContextTransitioning?
    ) -> TimeInterval {
        ReviewPhotoTransitionAnimation.duration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        guard let browser = transitionContext.viewController(forKey: .to)
                as? ReviewPhotoBrowserController,
              let destinationView = transitionContext.view(forKey: .to) else {
            transitionContext.completeTransition(false)
            return
        }

        container.addSubview(destinationView)
        destinationView.frame = transitionContext.finalFrame(for: browser)
        destinationView.layoutIfNeeded()
        browser.scrollToInitialIndexIfNeeded()
        browser.collectionView.layoutIfNeeded()

        guard let thumbnail = browser.delegate?.photoBrowser(
            browser,
            thumbnailViewAt: browser.pageIndex
        ),
        let targetImageView = browser.visibleCell()?.transitionImageView,
        let image = targetImageView.image,
        !targetImageView.bounds.isEmpty else {
            fadeIn(destinationView, using: transitionContext)
            return
        }

        let startFrame = thumbnail.convert(thumbnail.bounds, to: container)
        let endFrame = targetImageView.convert(targetImageView.bounds, to: container)
        let startCrop = ReviewPhotoTransitionAnimation.normalizedCropRect(
            browser.transitionCropRect?(browser.pageIndex)
        )
        let zoomView = ReviewPhotoTransitionAnimation.zoomView(
            image: image,
            frame: startFrame,
            cropRect: startCrop,
            cornerRadius: thumbnail.layer.cornerRadius
        )

        browser.delegate?.photoBrowser(
            browser,
            setThumbnailHidden: true,
            at: browser.pageIndex
        )
        targetImageView.isHidden = true
        destinationView.backgroundColor = .clear
        container.addSubview(zoomView)

        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations {
            zoomView.frame = endFrame
            zoomView.layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            zoomView.layer.cornerRadius = 0
            destinationView.backgroundColor = .systemBackground
        }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            targetImageView.isHidden = false
            zoomView.removeFromSuperview()
            if !completed {
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: false,
                    at: browser.pageIndex
                )
                destinationView.removeFromSuperview()
            }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }

    private func fadeIn(
        _ destinationView: UIView,
        using transitionContext: UIViewControllerContextTransitioning
    ) {
        destinationView.alpha = 0
        destinationView.backgroundColor = .systemBackground
        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations { destinationView.alpha = 1 }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            if !completed { destinationView.removeFromSuperview() }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }
}

@MainActor
private final class ReviewPhotoDismissAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    func transitionDuration(
        using transitionContext: UIViewControllerContextTransitioning?
    ) -> TimeInterval {
        ReviewPhotoTransitionAnimation.duration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        guard let browser = transitionContext.viewController(forKey: .from)
                as? ReviewPhotoBrowserController,
              let sourceView = transitionContext.view(forKey: .from) else {
            transitionContext.completeTransition(false)
            return
        }

        if let destinationView = transitionContext.view(forKey: .to) {
            container.insertSubview(destinationView, belowSubview: sourceView)
            destinationView.alpha = 1
            destinationView.layoutIfNeeded()
        }

        guard let sourceImageView = browser.visibleCell()?.transitionImageView,
              let image = sourceImageView.image,
              !sourceImageView.bounds.isEmpty,
              let thumbnail = browser.delegate?.photoBrowser(
                browser,
                thumbnailViewAt: browser.pageIndex
              ) else {
            fadeOut(sourceView, browser: browser, using: transitionContext)
            return
        }

        let startFrame = sourceImageView.convert(sourceImageView.bounds, to: container)
        let endFrame = thumbnail.convert(thumbnail.bounds, to: container)
        let endCrop = ReviewPhotoTransitionAnimation.normalizedCropRect(
            browser.transitionCropRect?(browser.pageIndex)
        )
        let zoomView = ReviewPhotoTransitionAnimation.zoomView(
            image: image,
            frame: startFrame,
            cropRect: CGRect(x: 0, y: 0, width: 1, height: 1),
            cornerRadius: 0
        )

        sourceImageView.isHidden = true
        browser.delegate?.photoBrowser(
            browser,
            setThumbnailHidden: true,
            at: browser.pageIndex
        )
        container.addSubview(zoomView)

        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations {
            zoomView.frame = endFrame
            zoomView.layer.contentsRect = endCrop
            zoomView.layer.cornerRadius = thumbnail.layer.cornerRadius
            sourceView.backgroundColor = .clear
        }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            zoomView.removeFromSuperview()
            sourceImageView.isHidden = false
            if completed {
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: false,
                    at: browser.pageIndex
                )
                sourceView.removeFromSuperview()
                sourceView.backgroundColor = .systemBackground
            } else {
                sourceView.backgroundColor = .systemBackground
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: true,
                    at: browser.pageIndex
                )
            }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }

    private func fadeOut(
        _ sourceView: UIView,
        browser: ReviewPhotoBrowserController,
        using transitionContext: UIViewControllerContextTransitioning
    ) {
        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations { sourceView.alpha = 0 }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            sourceView.alpha = 1
            if completed {
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: false,
                    at: browser.pageIndex
                )
                sourceView.removeFromSuperview()
            }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }
}

@MainActor
private final class ReviewPhotoBrowserCell: JXZoomImageCell {
    static let reviewReuseIdentifier = "ReviewPhotoBrowserCell"
    var loadTask: Task<Void, Never>?

    private let outline = CAShapeLayer()
    private var labelViews: [UILabel] = []
    private var changeButtons: [UIButton] = []
    private var heads: [HeadDetection] = []
    private var onChange: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.isUserInteractionEnabled = true
        singleTapGesture.isEnabled = false
        outline.fillColor = UIColor.clear.cgColor
        outline.strokeColor = UIColor.systemYellow.cgColor
        outline.lineWidth = 3
        imageView.layer.addSublayer(outline)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        loadTask?.cancel()
        loadTask = nil
        heads = []
        onChange = nil
        outline.path = nil
        labelViews.forEach { $0.isHidden = true }
        changeButtons.forEach { $0.isHidden = true }
        super.prepareForReuse()
    }

    func configure(
        heads: [HeadDetection],
        label: String,
        onChange: @escaping () -> Void
    ) {
        self.heads = heads
        self.onChange = onChange
        ensureAnnotationViewCount(heads.count)
        for index in labelViews.indices {
            let isVisible = heads.indices.contains(index)
            labelViews[index].isHidden = !isVisible
            changeButtons[index].isHidden = !isVisible
            guard isVisible else { continue }
            labelViews[index].text = label
            labelViews[index].backgroundColor = heads[index].characterID == nil
                ? UIColor.systemOrange.withAlphaComponent(0.9)
                : UIColor.systemGreen.withAlphaComponent(0.9)
        }
        if heads.isEmpty { outline.path = nil }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !heads.isEmpty else { return }
        let bounds = imageView.bounds
        let outlinePath = UIBezierPath()
        for (index, head) in heads.enumerated() {
            let box = head.box
            let rect = CGRect(
                x: CGFloat(box.minX) * bounds.width,
                y: CGFloat(box.minY) * bounds.height,
                width: CGFloat(box.maxX - box.minX) * bounds.width,
                height: CGFloat(box.maxY - box.minY) * bounds.height
            ).intersection(bounds)
            outlinePath.append(
                UIBezierPath(roundedRect: rect, cornerRadius: 4)
            )
            changeButtons[index].frame = rect
            let labelView = labelViews[index]
            let labelSize = labelView.sizeThatFits(
                CGSize(width: 130, height: 24)
            )
            let width = min(max(labelSize.width + 16, 52), 130)
            let x = min(
                max(rect.midX - width / 2, 0),
                max(0, bounds.width - width)
            )
            let y = min(rect.maxY + 5, max(0, bounds.height - 24))
            labelView.frame = CGRect(x: x, y: y, width: width, height: 24)
        }
        outline.path = outlinePath.cgPath
    }

    private func ensureAnnotationViewCount(_ count: Int) {
        while labelViews.count < count {
            let labelView = UILabel()
            labelView.font = .boldSystemFont(ofSize: 12)
            labelView.textColor = .white
            labelView.textAlignment = .center
            labelView.layer.cornerRadius = 12
            labelView.clipsToBounds = true
            imageView.addSubview(labelView)
            labelViews.append(labelView)

            let changeButton = UIButton(type: .custom)
            changeButton.addTarget(
                self,
                action: #selector(changeCharacter),
                for: .touchUpInside
            )
            imageView.addSubview(changeButton)
            changeButtons.append(changeButton)
        }
    }

    @objc private func changeCharacter() {
        onChange?()
    }
}

@MainActor
private final class ReviewPhotoBrowserChromeModel {
    var pageIndex = 0
    let labels: [String]
    let onClose: () -> Void
    let onChange: () -> Void

    init(labels: [String], onClose: @escaping () -> Void, onChange: @escaping () -> Void) {
        self.labels = labels
        self.onClose = onClose
        self.onChange = onChange
    }
}

@MainActor
private struct ReviewPhotoBrowserTitleView: View {
    let name: String
    let position: String

    var body: some View {
        titleSurface
    }

    private var title: some View {
        VStack(spacing: 2) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(position)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    @ViewBuilder
    private var titleSurface: some View {
        if #available(iOS 26.0, *) {
            title.glassEffect(in: .capsule)
        } else {
            title.background(.thinMaterial, in: Capsule())
        }
    }
}

@MainActor
private final class ReviewPhotoBrowserTitleContainer: UIView {
    private var measuredSize = CGSize(width: 1, height: 44)

    override var intrinsicContentSize: CGSize {
        measuredSize
    }

    func updateMeasuredSize(_ size: CGSize) {
        let nextSize = CGSize(
            width: max(1, ceil(size.width)),
            height: max(1, ceil(size.height))
        )
        guard nextSize != measuredSize else { return }
        measuredSize = nextSize
        invalidateIntrinsicContentSize()
    }
}

@MainActor
private final class ReviewPhotoBrowserChromeOverlay: UIView, @preconcurrency JXPhotoBrowserOverlay {
    private let model: ReviewPhotoBrowserChromeModel
    private let navigationBar = UINavigationBar()
    private let titleContainer = ReviewPhotoBrowserTitleContainer()
    private var titleHostingController: UIHostingController<ReviewPhotoBrowserTitleView>?
    private weak var browserView: UIView?

    init(labels: [String], onClose: @escaping () -> Void, onChange: @escaping () -> Void) {
        model = ReviewPhotoBrowserChromeModel(
            labels: labels,
            onClose: onClose,
            onChange: onChange
        )
        super.init(frame: .zero)
        alpha = 0
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setup(with browser: JXPhotoBrowserViewController) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: browser.view.topAnchor),
            leadingAnchor.constraint(equalTo: browser.view.leadingAnchor),
            trailingAnchor.constraint(equalTo: browser.view.trailingAnchor),
            bottomAnchor.constraint(equalTo: browser.view.bottomAnchor)
        ])

        browserView = browser.view
        let host = UIHostingController(rootView: makeTitleView(for: model.pageIndex))
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        host.view.translatesAutoresizingMaskIntoConstraints = false
        browser.addChild(host)
        titleContainer.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: titleContainer.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: titleContainer.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: titleContainer.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: titleContainer.bottomAnchor)
        ])
        host.didMove(toParent: browser)

        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.tintColor = .label
        navigationBar.translatesAutoresizingMaskIntoConstraints = false

        let navigationItem = UINavigationItem()
        let closeItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"),
            style: .plain,
            target: self,
            action: #selector(closeTapped)
        )
        closeItem.accessibilityLabel = "닫기"
        navigationItem.leftBarButtonItem = closeItem
        navigationItem.titleView = titleContainer

        let changeItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.triangle.2.circlepath"),
            style: .plain,
            target: self,
            action: #selector(changeTapped)
        )
        changeItem.accessibilityLabel = "캐릭터 변경"
        navigationItem.rightBarButtonItem = changeItem
        navigationBar.setItems([navigationItem], animated: false)

        addSubview(navigationBar)
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: browser.view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        titleHostingController = host
        browser.view.layoutIfNeeded()
        updateTitleSize()
    }

    func reloadData(numberOfItems: Int, pageIndex: Int) {
        updateTitle(for: pageIndex)
    }

    func didChangedPageIndex(_ index: Int) {
        updateTitle(for: index)
    }

    func show(animated: Bool) {
        UIView.animate(
            withDuration: animated ? 0.2 : 0.12,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.alpha = animated ? 1 : 0
        }
    }

    func setDismissProgress(_ progress: CGFloat) {
        alpha = 1 - min(max(progress, 0), 1)
    }

    @objc private func closeTapped() {
        model.onClose()
    }

    @objc private func changeTapped() {
        model.onChange()
    }

    private func updateTitle(for pageIndex: Int) {
        model.pageIndex = pageIndex
        titleHostingController?.rootView = makeTitleView(for: pageIndex)
        updateTitleSize()
        navigationBar.setNeedsLayout()
    }

    private func makeTitleView(for pageIndex: Int) -> ReviewPhotoBrowserTitleView {
        let name = model.labels.indices.contains(pageIndex) ? model.labels[pageIndex] : "미등록"
        let displayedIndex = model.labels.isEmpty ? 0 : min(max(pageIndex + 1, 1), model.labels.count)
        return ReviewPhotoBrowserTitleView(
            name: name,
            position: "\(displayedIndex)/\(model.labels.count)"
        )
    }

    private func updateTitleSize() {
        guard let host = titleHostingController else { return }
        let containerWidth = bounds.width > 0 ? bounds.width : browserView?.bounds.width ?? 0
        let maximumWidth = max(1, containerWidth - 160)
        let fittedSize = host.sizeThatFits(in: CGSize(width: maximumWidth, height: 44))
        titleContainer.updateMeasuredSize(
            CGSize(width: min(fittedSize.width, maximumWidth), height: 44)
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateTitleSize()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let navigationPoint = convert(point, to: navigationBar)
        return navigationBar.point(inside: navigationPoint, with: event)
    }
}
