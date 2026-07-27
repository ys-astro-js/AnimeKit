@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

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
final class ReviewPhotoBrowserPresenter: NSObject, @preconcurrency JXPhotoBrowserDelegate {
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
            subtitles: items.map(\.subtitle),
            actionConfiguration: request.actionConfiguration,
            onBack: { [weak browser] in browser?.dismissViewer() },
            onAction: { [weak self, weak browser] sourceItem in
                guard let self, let browser else { return }
                guard self.items.indices.contains(browser.pageIndex) else { return }
                self.performAction(
                    for: self.items[browser.pageIndex],
                    from: sourceItem,
                    browser: browser
                )
            }
        )
        browser.chromeOverlay = chrome
        browser.addOverlay(chrome)
        self.browser = browser
        browser.present(from: viewController)
    }

    private func performAction(
        for item: PhotoBrowserItem,
        from sourceItem: UIBarButtonItem,
        browser: ReviewPhotoBrowserController
    ) {
        switch request.actionConfiguration.behavior {
        case .immediate:
            browser.dismissViewer {
                self.onPerformAction(item.actionIDs)
            }

        case let .destructiveConfirmation(message, actionTitle):
            let confirmation = DestructiveActionSheetFactory.make(
                message: message,
                actionTitle: actionTitle
            ) { [weak browser] in
                browser?.dismissViewer {
                    self.onPerformAction(item.actionIDs)
                }
            }
            confirmation.popoverPresentationController?.sourceItem = sourceItem
            browser.present(confirmation, animated: true)
        }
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
        guard let thumbnailRequest = PhotoThumbnailRequest(
            assetIdentifier: item.assetIdentifier,
            viewSize: browser.view.bounds.size,
            displayScale: browser.traitCollection.displayScale
        ) else {
            return
        }
        cell.loadTask = Task { [weak cell, photos] in
            let image = await photos.thumbnail(
                for: thumbnailRequest.assetIdentifier,
                size: thumbnailRequest.size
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
