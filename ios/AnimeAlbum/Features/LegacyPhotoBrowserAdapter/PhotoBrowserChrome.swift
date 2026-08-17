@preconcurrency import JXPhotoBrowser
import UIKit

@MainActor
final class ReviewPhotoBrowserChromeModel {
    var pageIndex = 0
    var isVisible = true
    var labels: [String]
    var subtitles: [String?]
    let actionConfiguration: PhotoBrowserActionConfiguration
    let assetActionConfiguration: PhotoBrowserAssetActionConfiguration?
    let onBack: () -> Void
    let onAction: () -> Void
    let onReanalyze: () -> Void
    let onDelete: (PhotoBrowserDeletionAction) -> Void

    init(
        labels: [String],
        subtitles: [String?],
        actionConfiguration: PhotoBrowserActionConfiguration,
        assetActionConfiguration: PhotoBrowserAssetActionConfiguration?,
        onBack: @escaping () -> Void,
        onAction: @escaping () -> Void,
        onReanalyze: @escaping () -> Void,
        onDelete: @escaping (PhotoBrowserDeletionAction) -> Void
    ) {
        self.labels = labels
        self.subtitles = subtitles
        self.actionConfiguration = actionConfiguration
        self.assetActionConfiguration = assetActionConfiguration
        self.onBack = onBack
        self.onAction = onAction
        self.onReanalyze = onReanalyze
        self.onDelete = onDelete
    }

    var name: String {
        labels.indices.contains(pageIndex)
            ? labels[pageIndex]
            : "검토 필요"
    }

    var position: String {
        if subtitles.indices.contains(pageIndex),
           let subtitle = subtitles[pageIndex] {
            return subtitle
        }
        let displayedIndex = labels.isEmpty
            ? 0
            : min(max(pageIndex + 1, 1), labels.count)
        return "\(displayedIndex)/\(labels.count)"
    }
}

@MainActor
final class ReviewPhotoBrowserChromeOverlay: UIView, @preconcurrency JXPhotoBrowserOverlay {
    private let model: ReviewPhotoBrowserChromeModel
    private let scrubberItems: [ReviewPhotoBrowserScrubberItem]
    private let photos: any PhotoThumbnailProviding
    private let onPageChange: (Int) -> Void
    private let navigationBar = UINavigationBar()
    private let navigationItem = UINavigationItem()
    private let titleContrastController =
        ReviewPhotoBrowserTitleContrastController()
    private let bottomControlsContainer = UIView()
    private let bottomToolbar = UIToolbar()
    private var scrubber: ReviewPhotoBrowserScrubberView?
    private var isScrubberVisible = true
    private var deleteItem: UIBarButtonItem?
    private weak var browser: JXPhotoBrowserViewController?

    init(
        items: [PhotoBrowserItem],
        photos: any PhotoThumbnailProviding,
        actionConfiguration: PhotoBrowserActionConfiguration,
        assetActionConfiguration: PhotoBrowserAssetActionConfiguration?,
        onBack: @escaping () -> Void,
        onAction: @escaping () -> Void,
        onReanalyze: @escaping () -> Void,
        onPageChange: @escaping (Int) -> Void,
        onDelete: @escaping (PhotoBrowserDeletionAction) -> Void
    ) {
        model = ReviewPhotoBrowserChromeModel(
            labels: items.map(\.title),
            subtitles: items.map(\.subtitle),
            actionConfiguration: actionConfiguration,
            assetActionConfiguration: assetActionConfiguration,
            onBack: onBack,
            onAction: onAction,
            onReanalyze: onReanalyze,
            onDelete: onDelete
        )
        scrubberItems = items.map {
            ReviewPhotoBrowserScrubberItem(
                id: $0.id,
                assetIdentifier: $0.assetIdentifier,
                accessibilityLabel: $0.title
            )
        }
        self.photos = photos
        self.onPageChange = onPageChange
        super.init(frame: .zero)
        alpha = 0
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setup(with browser: JXPhotoBrowserViewController) {
        self.browser = browser
        configureOverlayConstraints(in: browser)
        configureBottomControlsContainer(in: browser)
        configureNavigationBar(in: browser)
        configureScrubber(in: browser)
        configurePlatformEffects(in: browser)

        browser.view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()
        titleContrastController.connect(
            browser: browser,
            navigationBar: navigationBar
        )
        updateTitle(for: model.pageIndex)
        titleContrastController.scheduleUpdate()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (overlay: ReviewPhotoBrowserChromeOverlay, _) in
            overlay.titleContrastController.traitCollectionDidChange()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        titleContrastController.layoutDidChange(to: bounds.size)
    }

    private func configureOverlayConstraints(
        in browser: JXPhotoBrowserViewController
    ) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: browser.view.topAnchor),
            leadingAnchor.constraint(equalTo: browser.view.leadingAnchor),
            trailingAnchor.constraint(equalTo: browser.view.trailingAnchor),
            bottomAnchor.constraint(equalTo: browser.view.bottomAnchor)
        ])
    }

    private func configureNavigationBar(
        in browser: JXPhotoBrowserViewController
    ) {
        if #unavailable(iOS 26.0) {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithTransparentBackground()
            appearance.backgroundColor = .clear
            appearance.shadowColor = .clear
            navigationBar.standardAppearance = appearance
            navigationBar.scrollEdgeAppearance = appearance
            navigationBar.compactAppearance = appearance
            titleContrastController.titleView.setLegacyMaterialVisible(true)
        }
        navigationBar.translatesAutoresizingMaskIntoConstraints = false

        let backItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"),
            style: .plain,
            target: self,
            action: #selector(backTapped)
        )
        backItem.accessibilityLabel = "뒤로"
        navigationItem.leftBarButtonItems = [backItem]

        if model.assetActionConfiguration == nil {
            navigationItem.rightBarButtonItems = [makePrimaryActionItem()]
        } else {
            navigationItem.rightBarButtonItems = [makeMoreItem()]
            configureBottomToolbar()
        }
        navigationItem.titleView = titleContrastController.titleView
        navigationBar.setItems([navigationItem], animated: false)

        addSubview(navigationBar)
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: browser.view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    private func configureBottomControlsContainer(
        in browser: JXPhotoBrowserViewController
    ) {
        bottomControlsContainer.backgroundColor = .clear
        bottomControlsContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomControlsContainer)
        NSLayoutConstraint.activate([
            bottomControlsContainer.leadingAnchor.constraint(
                equalTo: leadingAnchor
            ),
            bottomControlsContainer.trailingAnchor.constraint(
                equalTo: trailingAnchor
            ),
            bottomControlsContainer.bottomAnchor.constraint(
                equalTo: browser.view.safeAreaLayoutGuide.bottomAnchor
            ),
        ])
    }

    private func configurePlatformEffects(
        in browser: JXPhotoBrowserViewController
    ) {
        if #available(iOS 26.0, *) {
            configureScrollEdgeEffects(in: browser)
        }
    }

    private func configureScrubber(
        in browser: JXPhotoBrowserViewController
    ) {
        let scrubber = ReviewPhotoBrowserScrubberView(
            items: scrubberItems,
            photos: photos
        )
        scrubber.onSelectItem = { [weak browser] index in
            if let reviewBrowser = browser as? ReviewPhotoBrowserController {
                reviewBrowser.selectScrubberItem(at: index)
            } else {
                browser?.scrollToPage(at: index, animated: false)
            }
        }
        scrubber.translatesAutoresizingMaskIntoConstraints = false
        bottomControlsContainer.addSubview(scrubber)
        let bottomAnchor = bottomToolbar.superview == nil
            ? bottomControlsContainer.bottomAnchor
            : bottomToolbar.topAnchor
        NSLayoutConstraint.activate([
            bottomControlsContainer.topAnchor.constraint(
                equalTo: scrubber.topAnchor
            ),
            scrubber.leadingAnchor.constraint(
                equalTo: bottomControlsContainer.leadingAnchor,
                constant: 20
            ),
            scrubber.trailingAnchor.constraint(
                equalTo: bottomControlsContainer.trailingAnchor,
                constant: -20
            ),
            scrubber.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            scrubber.heightAnchor.constraint(
                equalToConstant: ReviewPhotoBrowserScrubberView.preferredHeight
            ),
        ])
        self.scrubber = scrubber
    }

    private func configureBottomToolbar() {
        bottomToolbar.translatesAutoresizingMaskIntoConstraints = false

        let primaryItem = makePrimaryActionItem()
        let deleteItem = UIBarButtonItem(
            barButtonSystemItem: .trash,
            target: self,
            action: #selector(deleteTapped)
        )
        deleteItem.accessibilityLabel = "삭제"
        self.deleteItem = deleteItem
        bottomToolbar.items = [
            primaryItem,
            UIBarButtonItem(
                barButtonSystemItem: .flexibleSpace,
                target: nil,
                action: nil
            ),
            deleteItem,
        ]

        bottomControlsContainer.addSubview(bottomToolbar)
        NSLayoutConstraint.activate([
            bottomToolbar.leadingAnchor.constraint(
                equalTo: bottomControlsContainer.leadingAnchor
            ),
            bottomToolbar.trailingAnchor.constraint(
                equalTo: bottomControlsContainer.trailingAnchor
            ),
            bottomToolbar.bottomAnchor.constraint(
                equalTo: bottomControlsContainer.bottomAnchor
            ),
        ])
    }

    @available(iOS 26.0, *)
    private func configureScrollEdgeEffects(
        in browser: JXPhotoBrowserViewController
    ) {
        let contentScrollView = browser.collectionView
        contentScrollView.topEdgeEffect.style = .soft
        contentScrollView.bottomEdgeEffect.style = .soft

        let topInteraction = UIScrollEdgeElementContainerInteraction()
        topInteraction.scrollView = contentScrollView
        topInteraction.edge = .top
        navigationBar.addInteraction(topInteraction)

        let bottomInteraction = UIScrollEdgeElementContainerInteraction()
        bottomInteraction.scrollView = contentScrollView
        bottomInteraction.edge = .bottom
        bottomControlsContainer.addInteraction(bottomInteraction)
    }

    private func makePrimaryActionItem() -> UIBarButtonItem {
        let item: UIBarButtonItem
        let systemImage = model.assetActionConfiguration?.primarySystemImage
            ?? model.actionConfiguration.systemImage
        if let systemImage {
            item = UIBarButtonItem(
                image: UIImage(systemName: systemImage),
                style: .plain,
                target: self,
                action: #selector(actionTapped)
            )
        } else {
            item = UIBarButtonItem(
                title: model.actionConfiguration.title,
                style: .plain,
                target: self,
                action: #selector(actionTapped)
            )
        }
        item.accessibilityLabel = model.actionConfiguration.title
        return item
    }

    private func makeMoreItem() -> UIBarButtonItem {
        let menu = UIMenu(children: [
            UIAction(
                title: "다시 분석",
                image: UIImage(systemName: "arrow.clockwise")
            ) { [weak self] _ in
                self?.model.onReanalyze()
            },
        ])
        let item = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis"),
            menu: menu
        )
        item.accessibilityLabel = "메뉴"
        return item
    }

    func reloadData(numberOfItems: Int, pageIndex: Int) {
        titleContrastController.resetForContentChange()
        updateTitle(for: pageIndex)
        scrubber?.selectItem(at: pageIndex, animated: false)
        setScrubberVisible(true, animated: false)
    }

    func removeItems(at indices: IndexSet) {
        guard indices.allSatisfy({
            model.labels.indices.contains($0)
                && model.subtitles.indices.contains($0)
        }) else {
            assertionFailure("사진 브라우저 제목과 제거 대상이 일치하지 않습니다.")
            return
        }
        for index in indices.reversed() {
            model.labels.remove(at: index)
            model.subtitles.remove(at: index)
        }
        scrubber?.removeItems(at: indices)
    }

    func didChangedPageIndex(_ index: Int) {
        if model.pageIndex != index {
            titleContrastController.resetForContentChange()
        }
        updateTitle(for: index)
        scrubber?.selectItem(at: index, animated: true)
        onPageChange(index)
        titleContrastController.scheduleUpdate()
    }

    func scheduleTitleContrastUpdate() {
        titleContrastController.scheduleUpdate()
    }

    func followPagePosition(_ position: CGFloat) {
        scrubber?.followPagePosition(position)
    }

    func finishFollowingPageSwipe(at index: Int) {
        scrubber?.finishFollowingPageSwipe(at: index)
    }

    func cancelVisibleScrubberLoads() {
        scrubber?.cancelVisibleLoadTasks()
    }

    func reloadVisibleScrubberThumbnails() {
        scrubber?.reloadVisibleThumbnails()
    }

    func setScrubberVisible(_ visible: Bool, animated: Bool) {
        guard isScrubberVisible != visible, let scrubber else { return }
        isScrubberVisible = visible
        scrubber.isUserInteractionEnabled = visible
        let changes = {
            scrubber.alpha = visible ? 1 : 0
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            changes()
            return
        }
        UIView.animate(
            withDuration: 0.2,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction],
            animations: changes
        )
    }

    func setVisible(_ visible: Bool, animated: Bool) {
        model.isVisible = visible
        isUserInteractionEnabled = visible

        let shouldAnimate = animated && !UIAccessibility.isReduceMotionEnabled
        guard shouldAnimate else {
            alpha = visible ? 1 : 0
            return
        }
        UIView.animate(
            withDuration: 0.2,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.alpha = visible ? 1 : 0
        }
    }

    func setDismissProgress(_ progress: CGFloat) {
        alpha = model.isVisible
            ? 1 - min(max(progress, 0), 1)
            : 0
    }

    @objc private func backTapped() {
        model.onBack()
    }

    @objc private func actionTapped() {
        switch model.actionConfiguration.behavior {
        case .immediate:
            model.onAction()
        case let .destructiveConfirmation(message, actionTitle):
            presentConfirmation(message: message, actionTitle: actionTitle)
        }
    }

    @objc private func deleteTapped() {
        guard let configuration = model.assetActionConfiguration else {
            return
        }
        presentDeletionConfirmation(configuration)
    }

    private func presentDeletionConfirmation(
        _ configuration: PhotoBrowserAssetActionConfiguration
    ) {
        guard let browser, browser.presentedViewController == nil else { return }

        let alert = UIAlertController(
            title: configuration.deletionTitle,
            message: nil,
            preferredStyle: .actionSheet
        )
        alert.addAction(
            UIAlertAction(
                title: configuration.removeActionTitle,
                style: configuration.isRemoveActionDestructive
                    ? .destructive
                    : .default
            ) { [weak self] _ in
                self?.model.onDelete(configuration.removeAction)
            }
        )
        if let deleteActionTitle = configuration.deleteActionTitle {
            alert.addAction(
                UIAlertAction(
                    title: deleteActionTitle,
                    style: .destructive
                ) { [weak self] _ in
                    self?.model.onDelete(.deleteFromPhotoLibrary)
                }
            )
        }
        alert.addAction(UIAlertAction(title: "취소", style: .cancel))
        alert.popoverPresentationController?.barButtonItem = deleteItem
        browser.present(alert, animated: true)
    }

    private func presentConfirmation(message: String, actionTitle: String) {
        guard let browser, browser.presentedViewController == nil else { return }

        let alert = UIAlertController(
            title: nil,
            message: message,
            preferredStyle: .actionSheet
        )
        alert.addAction(
            UIAlertAction(title: actionTitle, style: .destructive) { [weak self] _ in
                self?.model.onAction()
            }
        )
        alert.addAction(UIAlertAction(title: "취소", style: .cancel))
        alert.popoverPresentationController?.sourceItem = navigationItem.rightBarButtonItem
        browser.present(alert, animated: true)
    }

    private func updateTitle(for pageIndex: Int) {
        model.pageIndex = pageIndex
        titleContrastController.updateTitle(
            name: model.name,
            position: model.position
        )
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let navigationPoint = convert(point, to: navigationBar)
        let bottomToolbarPoint = convert(point, to: bottomToolbar)
        let isInsideScrubber = scrubber.map {
            let scrubberPoint = convert(point, to: $0)
            return $0.alpha > 0.01
                && !$0.isHidden
                && $0.point(inside: scrubberPoint, with: event)
        } ?? false
        return navigationBar.point(inside: navigationPoint, with: event)
            || bottomToolbar.point(inside: bottomToolbarPoint, with: event)
            || isInsideScrubber
    }
}
