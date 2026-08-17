@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

extension View {
    func photoBrowser(
        photos: any PhotoThumbnailProviding,
        request: Binding<PhotoBrowserRequest?>,
        onPerformAction: @escaping (Set<UUID>) -> Void
    ) -> some View {
        background {
            PhotoBrowserPresentationHost(
                photos: photos,
                request: request,
                onPerformAction: onPerformAction
            )
            .frame(width: 0, height: 0)
        }
    }

    func photoBrowser<ActionContent: View>(
        photos: any PhotoThumbnailProviding,
        request: Binding<PhotoBrowserRequest?>,
        onReanalyze: @escaping (String) -> Void = { _ in },
        onDelete: @escaping (
            PhotoBrowserItem,
            PhotoBrowserDeletionAction
        ) async -> Bool = { _, _ in false },
        @ViewBuilder actionSheet: @escaping (
            Set<UUID>,
            @escaping (Set<UUID>) -> Void
        ) -> ActionContent
    ) -> some View {
        background {
            PhotoBrowserPresentationHost(
                photos: photos,
                request: request,
                onReanalyze: onReanalyze,
                onDelete: onDelete,
                actionSheet: actionSheet
            )
            .frame(width: 0, height: 0)
        }
    }
}

@MainActor
private struct PhotoBrowserPresentationHost: UIViewControllerRepresentable {
    let photos: any PhotoThumbnailProviding
    @Binding var request: PhotoBrowserRequest?
    @Environment(\.scenePhase) private var scenePhase
    private let makeActionSheetPresenter: ((
        Set<UUID>,
        @escaping (Set<UUID>) -> Void,
        @escaping () -> Void
    ) -> any PhotoBrowserActionSheetPresenting)?
    private let onPerformAction: (Set<UUID>) -> Void
    private let onReanalyze: (String) -> Void
    private let onDelete: (
        PhotoBrowserItem,
        PhotoBrowserDeletionAction
    ) async -> Bool

    init(
        photos: any PhotoThumbnailProviding,
        request: Binding<PhotoBrowserRequest?>,
        onPerformAction: @escaping (Set<UUID>) -> Void
    ) {
        self.photos = photos
        _request = request
        makeActionSheetPresenter = nil
        self.onPerformAction = onPerformAction
        onReanalyze = { _ in }
        onDelete = { _, _ in false }
    }

    init<ActionContent: View>(
        photos: any PhotoThumbnailProviding,
        request: Binding<PhotoBrowserRequest?>,
        onReanalyze: @escaping (String) -> Void,
        onDelete: @escaping (
            PhotoBrowserItem,
            PhotoBrowserDeletionAction
        ) async -> Bool,
        @ViewBuilder actionSheet: @escaping (
            Set<UUID>,
            @escaping (Set<UUID>) -> Void
        ) -> ActionContent
    ) {
        self.photos = photos
        _request = request
        makeActionSheetPresenter = { headIDs, onAssigned, onDismiss in
            PhotoBrowserActionSheetPresenter(
                content: actionSheet(headIDs, onAssigned),
                onDismiss: onDismiss
            )
        }
        onPerformAction = { _ in }
        self.onReanalyze = onReanalyze
        self.onDelete = onDelete
    }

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
        context.coordinator.updateScenePhase(scenePhase)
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
                makeActionSheetPresenter: parent.makeActionSheetPresenter,
                onPerformAction: parent.onPerformAction,
                onReanalyze: parent.onReanalyze,
                onDelete: parent.onDelete
            ) { [weak self] in
                guard let self else { return }
                self.presenter = nil
                self.presentedRequestID = nil
                self.parent.request = nil
            }
            self.presenter = presenter
            presenter.handleScenePhase(parent.scenePhase)
            presenter.present(from: controller)
        }

        func updateScenePhase(_ phase: ScenePhase) {
            presenter?.handleScenePhase(phase)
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
private protocol PhotoBrowserActionSheetPresenting: AnyObject {
    func present(from viewController: UIViewController)
}

@MainActor
private final class PhotoBrowserActionSheetPresenter<Content: View>:
    PhotoBrowserActionSheetPresenting
{
    private let content: Content
    private let onDismiss: () -> Void
    private var hostingController:
        UIHostingController<PhotoBrowserActionSheetPresentation<Content>>?

    init(content: Content, onDismiss: @escaping () -> Void) {
        self.content = content
        self.onDismiss = onDismiss
    }

    func present(from viewController: UIViewController) {
        guard hostingController == nil else { return }
        let rootView = PhotoBrowserActionSheetPresentation(
            content: content
        ) { [weak self] in
            self?.didDismiss()
        }
        let hostingController = UIHostingController(rootView: rootView)
        hostingController.view.backgroundColor = .clear
        hostingController.view.isUserInteractionEnabled = false
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        self.hostingController = hostingController

        viewController.addChild(hostingController)
        viewController.view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(
                equalTo: viewController.view.topAnchor
            ),
            hostingController.view.leadingAnchor.constraint(
                equalTo: viewController.view.leadingAnchor
            ),
            hostingController.view.widthAnchor.constraint(equalToConstant: 1),
            hostingController.view.heightAnchor.constraint(equalToConstant: 1)
        ])
        hostingController.didMove(toParent: viewController)
    }

    private func didDismiss() {
        guard let hostingController else { return }
        hostingController.willMove(toParent: nil)
        hostingController.view.removeFromSuperview()
        hostingController.removeFromParent()
        self.hostingController = nil
        onDismiss()
    }
}

private struct PhotoBrowserActionSheetPresentation<Content: View>: View {
    let content: Content
    let onDismiss: () -> Void
    @State private var presentation: Presentation?

    var body: some View {
        Color.clear
            .onAppear {
                presentation = Presentation()
            }
            .sheet(item: $presentation, onDismiss: onDismiss) { _ in
                content
            }
    }

    private struct Presentation: Identifiable {
        let id = UUID()
    }
}

struct PhotoBrowserItemRemovalPlan {
    let removedIndices: IndexSet
    let removedItemIDs: Set<UUID>
    let targetItem: PhotoBrowserItem?
    let targetIndex: Int

    static func assignment(
        items: [PhotoBrowserItem],
        changedHeadIDs: Set<UUID>,
        currentItemID: UUID
    ) -> Self? {
        let itemIDs = Set(
            items.lazy
                .filter { !$0.actionIDs.isDisjoint(with: changedHeadIDs) }
                .map(\.id)
        )
        return Self(
            items: items,
            removingItemIDs: itemIDs,
            currentItemID: currentItemID
        )
    }

    static func deletion(
        items: [PhotoBrowserItem],
        currentItemID: UUID
    ) -> Self? {
        Self(
            items: items,
            removingItemIDs: [currentItemID],
            currentItemID: currentItemID
        )
    }

    private init?(
        items: [PhotoBrowserItem],
        removingItemIDs: Set<UUID>,
        currentItemID: UUID
    ) {
        guard let currentIndex = items.firstIndex(where: {
            $0.id == currentItemID
        }) else { return nil }

        let removedIndices = IndexSet(
            items.indices.filter { removingItemIDs.contains(items[$0].id) }
        )
        guard removedIndices.contains(currentIndex) else { return nil }

        let remainingIndices = items.indices.filter {
            !removedIndices.contains($0)
        }
        let targetOriginalIndex = remainingIndices.last { $0 < currentIndex }
            ?? remainingIndices.first { $0 > currentIndex }

        self.removedIndices = removedIndices
        self.removedItemIDs = Set(removedIndices.map { items[$0].id })
        targetItem = targetOriginalIndex.map { items[$0] }
        targetIndex = targetOriginalIndex.flatMap {
            remainingIndices.firstIndex(of: $0)
        } ?? 0
    }
}

@MainActor
final class ReviewPhotoBrowserPresenter: NSObject, @preconcurrency JXPhotoBrowserDelegate {
    private struct PendingCharacterChange {
        let itemID: UUID
        let changedHeadIDs: Set<UUID>
    }

    private enum LoadedImageCachePolicy {
        static let countLimit = 3
        static let totalCostLimit = 64 * 1_024 * 1_024
    }

    private let photos: any PhotoThumbnailProviding
    private let request: PhotoBrowserRequest
    private var items: [PhotoBrowserItem]
    private let initialIndex: Int
    private let makeActionSheetPresenter: ((
        Set<UUID>,
        @escaping (Set<UUID>) -> Void,
        @escaping () -> Void
    ) -> any PhotoBrowserActionSheetPresenting)?
    private let onPerformAction: (Set<UUID>) -> Void
    private let onReanalyze: (String) -> Void
    private let onDelete: (
        PhotoBrowserItem,
        PhotoBrowserDeletionAction
    ) async -> Bool
    private let onDismiss: () -> Void
    private weak var browser: ReviewPhotoBrowserController?
    private var actionSheetPresenter:
        (any PhotoBrowserActionSheetPresenting)?
    private let loadedImageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = LoadedImageCachePolicy.countLimit
        cache.totalCostLimit = LoadedImageCachePolicy.totalCostLimit
        return cache
    }()
    private var pendingCharacterChange: PendingCharacterChange?
    private var isPerformingItemAction = false
    private var screenSizedItemIDs = Set<UUID>()
    private var scenePhase: ScenePhase = .active

    fileprivate init(
        photos: any PhotoThumbnailProviding,
        request: PhotoBrowserRequest,
        makeActionSheetPresenter: ((
            Set<UUID>,
            @escaping (Set<UUID>) -> Void,
            @escaping () -> Void
        ) -> any PhotoBrowserActionSheetPresenting)?,
        onPerformAction: @escaping (Set<UUID>) -> Void,
        onReanalyze: @escaping (String) -> Void,
        onDelete: @escaping (
            PhotoBrowserItem,
            PhotoBrowserDeletionAction
        ) async -> Bool,
        onDismiss: @escaping () -> Void
    ) {
        self.photos = photos
        self.request = request
        items = request.items
        initialIndex = items.firstIndex { $0.id == request.initialItemID } ?? 0
        self.makeActionSheetPresenter = makeActionSheetPresenter
        self.onPerformAction = onPerformAction
        self.onReanalyze = onReanalyze
        self.onDelete = onDelete
        self.onDismiss = onDismiss
        super.init()
        if let initialImage = request.initialImage {
            cacheLoadedImage(
                initialImage,
                for: request.initialItemID,
                isScreenSized: false
            )
        }
    }

    func present(from viewController: UIViewController) {
        guard !items.isEmpty else {
            onDismiss()
            return
        }

        let browser = ReviewPhotoBrowserController()
        browser.isZoomComparisonEnabled = request.isZoomComparisonEnabled
        browser.modalPresentationCapturesStatusBarAppearance = true
        browser.delegate = self
        browser.initialIndex = initialIndex
        browser.transitionType = .zoom
        browser.isLoopingEnabled = false
        browser.itemSpacing = ReviewPhotoBrowserController.pageSpacing
        browser.isDismissGestureEnabled = false
        browser.transitionCropRect = { [weak self] index in
            guard let self, self.items.indices.contains(index) else {
                return nil
            }
            return self.items[index].transitionCropRect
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
            items: items,
            photos: photos,
            actionConfiguration: request.actionConfiguration,
            assetActionConfiguration: request.assetActionConfiguration,
            onBack: { [weak browser] in browser?.dismissViewer() },
            onAction: { [weak self, weak browser] in
                guard let self, let browser else { return }
                guard self.items.indices.contains(browser.pageIndex) else { return }
                let item = self.items[browser.pageIndex]

                switch self.request.actionConfiguration.behavior {
                case .immediate:
                    guard browser.presentedViewController == nil,
                          self.actionSheetPresenter == nil,
                          !self.isPerformingItemAction else { return }
                    if let actionSheetPresenter = self.makeActionSheetPresenter?(
                        item.actionIDs,
                        { [weak self] changedHeadIDs in
                            self?.pendingCharacterChange = PendingCharacterChange(
                                itemID: item.id,
                                changedHeadIDs: changedHeadIDs
                            )
                        },
                        { [weak self] in
                            guard let self else { return }
                            self.actionSheetPresenter = nil
                            guard let pendingCharacterChange,
                                  pendingCharacterChange.itemID == item.id else {
                                return
                            }
                            self.pendingCharacterChange = nil
                            guard let plan = PhotoBrowserItemRemovalPlan.assignment(
                                items: self.items,
                                changedHeadIDs: pendingCharacterChange.changedHeadIDs,
                                currentItemID: item.id
                            ) else { return }
                            self.removeItems(
                                using: plan,
                                style: .characterChange
                            )
                        }
                    ) {
                        self.actionSheetPresenter = actionSheetPresenter
                        actionSheetPresenter.present(from: browser)
                    } else {
                        self.onPerformAction(item.actionIDs)
                    }

                case .destructiveConfirmation:
                    browser.dismissViewer {
                        self.onPerformAction(item.actionIDs)
                    }
                }
            },
            onReanalyze: { [weak self, weak browser] in
                guard let self,
                      let browser,
                      let item = self.itemDisplayed(in: browser) else {
                    return
                }
                browser.dismissViewer {
                    self.onReanalyze(item.assetIdentifier)
                }
            },
            onPageChange: { [weak self] index in
                guard let self, self.items.indices.contains(index) else {
                    return
                }
                self.request.onCurrentItemChange(self.items[index].id)
            },
            onDelete: { [weak self] action in
                guard let self,
                      let item = self.itemDisplayed(in: self.browser) else {
                    return
                }
                guard !self.isPerformingItemAction else { return }
                self.isPerformingItemAction = true
                self.browser?.setItemActionInteractionEnabled(false)
                Task { [weak self] in
                    guard let self else { return }
                    guard await self.onDelete(item, action) else {
                        self.isPerformingItemAction = false
                        self.browser?.setItemActionInteractionEnabled(true)
                        return
                    }
                    guard let plan = PhotoBrowserItemRemovalPlan.deletion(
                        items: self.items,
                        currentItemID: item.id
                    ) else {
                        self.isPerformingItemAction = false
                        self.browser?.setItemActionInteractionEnabled(true)
                        return
                    }
                    self.removeItems(using: plan, style: .deletion)
                }
            }
        )
        browser.chromeOverlay = chrome
        browser.addOverlay(chrome)
        self.browser = browser
        browser.present(from: viewController)
    }

    private func removeItems(
        using plan: PhotoBrowserItemRemovalPlan,
        style: ReviewPhotoBrowserItemTransitionStyle
    ) {
        guard let browser else {
            isPerformingItemAction = false
            return
        }
        isPerformingItemAction = true
        browser.setItemActionInteractionEnabled(false)

        Task { [weak self, weak browser] in
            guard let self, let browser else { return }
            let targetImage = await self.image(
                for: plan.targetItem,
                in: browser
            )
            guard plan.removedIndices.allSatisfy({ index in
                self.items.indices.contains(index)
                    && plan.removedItemIDs.contains(self.items[index].id)
            }) else {
                self.isPerformingItemAction = false
                browser.setItemActionInteractionEnabled(true)
                return
            }

            browser.performItemRemovalTransition(
                style: style,
                targetImage: targetImage,
                updates: { [weak self, weak browser] in
                    guard let self, let browser else { return }
                    for index in plan.removedIndices.reversed() {
                        self.removeLoadedImage(for: self.items[index].id)
                        self.items.remove(at: index)
                    }
                    browser.chromeOverlay?.removeItems(
                        at: plan.removedIndices
                    )
                    browser.initialIndex = plan.targetIndex
                    browser.reloadData(preservingCurrentPage: false)
                },
                completion: { [weak self, weak browser] in
                    guard let self, let browser else { return }
                    self.isPerformingItemAction = false
                    if self.items.isEmpty {
                        browser.dismissViewer(animated: false)
                    }
                }
            )
        }
    }

    private func image(
        for item: PhotoBrowserItem?,
        in browser: JXPhotoBrowserViewController
    ) async -> UIImage? {
        guard let item else { return nil }
        if let image = loadedImage(for: item.id) {
            return image
        }
        guard let thumbnailRequest = PhotoThumbnailRequest(
            assetIdentifier: item.assetIdentifier,
            viewSize: browser.view.bounds.size,
            displayScale: browser.traitCollection.displayScale
        ) else {
            return nil
        }
        let image = await photos.thumbnail(
            for: thumbnailRequest.assetIdentifier,
            size: thumbnailRequest.size
        )
        if let image {
            cacheLoadedImage(image, for: item.id, isScreenSized: true)
        }
        return image
    }

    private func loadedImage(for itemID: UUID) -> UIImage? {
        loadedImageCache.object(forKey: itemID.uuidString as NSString)
    }

    private func cacheLoadedImage(
        _ image: UIImage,
        for itemID: UUID,
        isScreenSized: Bool
    ) {
        let cost = image.cgImage.map {
            $0.bytesPerRow * $0.height
        } ?? 0
        loadedImageCache.setObject(
            image,
            forKey: itemID.uuidString as NSString,
            cost: cost
        )
        if isScreenSized {
            screenSizedItemIDs.insert(itemID)
        }
    }

    private func removeLoadedImage(for itemID: UUID) {
        loadedImageCache.removeObject(forKey: itemID.uuidString as NSString)
        screenSizedItemIDs.remove(itemID)
    }

    private func itemDisplayed(
        in browser: JXPhotoBrowserViewController?
    ) -> PhotoBrowserItem? {
        guard let browser, items.indices.contains(browser.pageIndex) else {
            return nil
        }
        return items[browser.pageIndex]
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
            itemID: item.id,
            heads: item.annotationHeads,
            highlightedCharacterID: item.highlightedCharacterID,
            characterLabelsByID: item.characterLabelsByID
        )
        let reviewBrowser = browser as? ReviewPhotoBrowserController
        if let reviewBrowser {
            cell.onSingleTap = { [weak reviewBrowser] in
                reviewBrowser?.toggleChromeVisibility()
            }
            cell.onZoomStateChanged = { [weak reviewBrowser, weak cell] isZoomed in
                guard let cell else { return }
                reviewBrowser?.updateScrubberVisibility(
                    for: cell,
                    isZoomed: isZoomed
                )
            }
            cell.onViewportChanged = { [weak reviewBrowser, weak cell] in
                guard let cell else { return }
                reviewBrowser?.updateChromeContrast(for: cell)
            }
            cell.setAnnotationsVisible(
                reviewBrowser.isChromeVisible,
                animated: false
            )
            reviewBrowser.updateScrubberVisibility(
                for: cell,
                isZoomed: cell.scrollView.zoomScale
                    > cell.scrollView.minimumZoomScale + 0.01
            )
        }
        (browser as? ReviewPhotoBrowserController)?.prioritizeDismiss(
            over: cell.scrollView
        )
        let cachedImage = loadedImage(for: item.id)
        cell.imageView.image = cachedImage
        reviewBrowser?.prepareZoomComparison(for: cell)
        reviewBrowser?.updateChromeContrast(for: cell)
        startLoadingImage(into: cell, item: item, in: browser)
    }

    func handleScenePhase(_ phase: ScenePhase) {
        let previous = scenePhase
        scenePhase = phase
        guard previous != phase else { return }
        if phase == .active {
            reloadVisibleImages()
        } else {
            cancelVisibleImageLoads()
        }
    }

    private func cancelVisibleImageLoads() {
        guard let browser else { return }
        browser.collectionView.visibleCells
            .compactMap { $0 as? ReviewPhotoBrowserCell }
            .forEach { cell in
                cell.loadTask?.cancel()
                cell.loadTask = nil
            }
        browser.chromeOverlay?.cancelVisibleScrubberLoads()
    }

    private func reloadVisibleImages() {
        guard let browser else { return }
        for cell in browser.collectionView.visibleCells {
            guard let cell = cell as? ReviewPhotoBrowserCell,
                  let itemID = cell.representedItemID,
                  let item = items.first(where: { $0.id == itemID }) else {
                continue
            }
            startLoadingImage(into: cell, item: item, in: browser)
        }
        browser.chromeOverlay?.reloadVisibleScrubberThumbnails()
    }

    private func startLoadingImage(
        into cell: ReviewPhotoBrowserCell,
        item: PhotoBrowserItem,
        in browser: JXPhotoBrowserViewController
    ) {
        guard scenePhase == .active else { return }
        guard let thumbnailRequest = PhotoThumbnailRequest(
            assetIdentifier: item.assetIdentifier,
            viewSize: browser.view.bounds.size,
            displayScale: browser.traitCollection.displayScale
        ) else {
            return
        }
        if loadedImage(for: item.id) != nil,
           screenSizedItemIDs.contains(item.id) {
            return
        }
        let previewRequest = ReviewPhotoBrowserScrubberView.makeThumbnailRequest(
            assetIdentifier: item.assetIdentifier,
            displayScale: browser.traitCollection.displayScale
        )
        let displayedImage = cell.imageView.image
        let reviewBrowser = browser as? ReviewPhotoBrowserController
        cell.loadTask?.cancel()
        cell.loadTask = Task {
            [weak self, weak cell, weak reviewBrowser, photos] in
            async let screenImage = photos.thumbnail(
                for: thumbnailRequest.assetIdentifier,
                size: thumbnailRequest.size
            )
            if displayedImage == nil, let previewRequest {
                let previewImage = await photos.thumbnail(
                    for: previewRequest.assetIdentifier,
                    size: previewRequest.size
                )
                guard !Task.isCancelled,
                      cell?.representedItemID == item.id else { return }
                if let previewImage {
                    cell?.imageView.image = previewImage
                    cell?.setNeedsLayout()
                    if let cell {
                        reviewBrowser?.updateChromeContrast(for: cell)
                    }
                }
            }
            let image = await screenImage
            guard !Task.isCancelled, let image else { return }
            guard cell?.representedItemID == item.id else { return }
            self?.cacheLoadedImage(image, for: item.id, isScreenSized: true)
            cell?.imageView.image = image
            cell?.setNeedsLayout()
            if let cell {
                reviewBrowser?.updateChromeContrast(for: cell)
            }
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
