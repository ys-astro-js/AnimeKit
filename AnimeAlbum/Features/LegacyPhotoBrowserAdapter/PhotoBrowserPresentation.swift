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
        ) -> Void = { _, _ in },
        @ViewBuilder actionSheet: @escaping (Set<UUID>) -> ActionContent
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
    private let makeActionSheetPresenter: ((
        Set<UUID>,
        @escaping () -> Void
    ) -> any PhotoBrowserActionSheetPresenting)?
    private let onPerformAction: (Set<UUID>) -> Void
    private let onReanalyze: (String) -> Void
    private let onDelete: (
        PhotoBrowserItem,
        PhotoBrowserDeletionAction
    ) -> Void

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
        onDelete = { _, _ in }
    }

    init<ActionContent: View>(
        photos: any PhotoThumbnailProviding,
        request: Binding<PhotoBrowserRequest?>,
        onReanalyze: @escaping (String) -> Void,
        onDelete: @escaping (
            PhotoBrowserItem,
            PhotoBrowserDeletionAction
        ) -> Void,
        @ViewBuilder actionSheet: @escaping (Set<UUID>) -> ActionContent
    ) {
        self.photos = photos
        _request = request
        makeActionSheetPresenter = { headIDs, onDismiss in
            PhotoBrowserActionSheetPresenter(
                content: actionSheet(headIDs),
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

@MainActor
final class ReviewPhotoBrowserPresenter: NSObject, @preconcurrency JXPhotoBrowserDelegate {
    private let photos: any PhotoThumbnailProviding
    private let request: PhotoBrowserRequest
    private let items: [PhotoBrowserItem]
    private let initialIndex: Int
    private let makeActionSheetPresenter: ((
        Set<UUID>,
        @escaping () -> Void
    ) -> any PhotoBrowserActionSheetPresenting)?
    private let onPerformAction: (Set<UUID>) -> Void
    private let onReanalyze: (String) -> Void
    private let onDelete: (
        PhotoBrowserItem,
        PhotoBrowserDeletionAction
    ) -> Void
    private let onDismiss: () -> Void
    private weak var browser: ReviewPhotoBrowserController?
    private var actionSheetPresenter:
        (any PhotoBrowserActionSheetPresenting)?

    fileprivate init(
        photos: any PhotoThumbnailProviding,
        request: PhotoBrowserRequest,
        makeActionSheetPresenter: ((
            Set<UUID>,
            @escaping () -> Void
        ) -> any PhotoBrowserActionSheetPresenting)?,
        onPerformAction: @escaping (Set<UUID>) -> Void,
        onReanalyze: @escaping (String) -> Void,
        onDelete: @escaping (
            PhotoBrowserItem,
            PhotoBrowserDeletionAction
        ) -> Void,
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
    }

    func present(from viewController: UIViewController) {
        guard !items.isEmpty else {
            onDismiss()
            return
        }

        let browser = ReviewPhotoBrowserController()
        browser.modalPresentationCapturesStatusBarAppearance = true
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
            assetActionConfiguration: request.assetActionConfiguration,
            onBack: { [weak browser] in browser?.dismissViewer() },
            onAction: { [weak self, weak browser] in
                guard let self, let browser else { return }
                guard self.items.indices.contains(browser.pageIndex) else { return }
                let item = self.items[browser.pageIndex]

                switch self.request.actionConfiguration.behavior {
                case .immediate:
                    guard browser.presentedViewController == nil,
                          self.actionSheetPresenter == nil else { return }
                    if let actionSheetPresenter = self.makeActionSheetPresenter?(
                        item.actionIDs,
                        { [weak self] in
                            self?.actionSheetPresenter = nil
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
            onOpenInPhotos: { [weak self, weak browser] in
                guard let item = self?.itemDisplayed(in: browser) else {
                    return
                }
                PhotosAppAssetOpener.open(
                    assetIdentifier: item.assetIdentifier
                )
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
            onDelete: { [weak self, weak browser] action in
                guard let self,
                      let browser,
                      let item = self.itemDisplayed(in: browser) else {
                    return
                }
                browser.dismissViewer {
                    self.onDelete(item, action)
                }
            }
        )
        browser.chromeOverlay = chrome
        browser.addOverlay(chrome)
        self.browser = browser
        browser.present(from: viewController)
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
            heads: item.annotationHeads,
            highlightedCharacterID: item.highlightedCharacterID,
            characterLabelsByID: item.characterLabelsByID
        )
        if let reviewBrowser = browser as? ReviewPhotoBrowserController {
            cell.onSingleTap = { [weak reviewBrowser] in
                reviewBrowser?.toggleChromeVisibility()
            }
            cell.setAnnotationsVisible(
                reviewBrowser.isChromeVisible,
                animated: false
            )
        }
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

@MainActor
private enum PhotosAppAssetOpener {
    static func open(assetIdentifier: String) {
        guard let url = PhotosAppAssetURL.url(
            assetIdentifier: assetIdentifier
        ) else {
            return
        }
        UIApplication.shared.open(url)
    }
}

enum PhotosAppAssetURL {
    static func url(assetIdentifier: String) -> URL? {
        guard let identifierComponent = assetIdentifier.split(
            separator: "/",
            maxSplits: 1
        ).first,
              UUID(uuidString: String(identifierComponent)) != nil else {
            return nil
        }

        var components = URLComponents()
        components.scheme = "photos-navigation"
        components.host = "album"
        components.queryItems = [
            URLQueryItem(name: "name", value: "recents"),
            URLQueryItem(
                name: "revealassetuuid",
                value: String(identifierComponent)
            ),
        ]
        return components.url
    }
}
