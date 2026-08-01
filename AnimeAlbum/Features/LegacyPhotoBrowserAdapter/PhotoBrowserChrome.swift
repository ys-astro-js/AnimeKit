@preconcurrency import JXPhotoBrowser
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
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
struct ReviewPhotoBrowserTitleView: View {
    let model: ReviewPhotoBrowserChromeModel

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 0) {
                if model.isVisible {
                    title
                        .glassEffect(.regular, in: .capsule)
                        .glassEffectTransition(.materialize)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.isVisible)
        } else {
            Group {
                if model.isVisible {
                    title
                        .background(.thinMaterial, in: Capsule())
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.isVisible)
        }
    }

    private var title: some View {
        VStack(spacing: 2) {
            Text(model.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(model.position)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 28)
        .frame(height: 44)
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
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: browser.view.topAnchor),
            leadingAnchor.constraint(equalTo: browser.view.leadingAnchor),
            trailingAnchor.constraint(equalTo: browser.view.trailingAnchor),
            bottomAnchor.constraint(equalTo: browser.view.bottomAnchor)
        ])

        if #unavailable(iOS 26.0) {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithTransparentBackground()
            appearance.backgroundColor = .clear
            appearance.shadowColor = .clear
            navigationBar.standardAppearance = appearance
            navigationBar.scrollEdgeAppearance = appearance
            navigationBar.compactAppearance = appearance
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
            configureBottomToolbar(in: browser)
        }
        navigationBar.setItems([navigationItem], animated: false)

        addSubview(navigationBar)
        configureScrubber(in: browser)
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: browser.view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        browser.view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()
        configureTitle()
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
        addSubview(scrubber)
        let bottomAnchor = bottomToolbar.superview == nil
            ? browser.view.safeAreaLayoutGuide.bottomAnchor
            : bottomToolbar.topAnchor
        NSLayoutConstraint.activate([
            scrubber.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            scrubber.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            scrubber.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            scrubber.heightAnchor.constraint(
                equalToConstant: ReviewPhotoBrowserScrubberView.preferredHeight
            ),
        ])
        self.scrubber = scrubber
    }

    private func configureBottomToolbar(
        in browser: JXPhotoBrowserViewController
    ) {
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

        addSubview(bottomToolbar)
        NSLayoutConstraint.activate([
            bottomToolbar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomToolbar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomToolbar.bottomAnchor.constraint(
                equalTo: browser.view.safeAreaLayoutGuide.bottomAnchor
            ),
        ])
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
        updateTitle(for: index)
        scrubber?.selectItem(at: index, animated: true)
        onPageChange(index)
    }

    func followPagePosition(_ position: CGFloat) {
        scrubber?.followPagePosition(position)
    }

    func finishFollowingPageSwipe(at index: Int) {
        scrubber?.finishFollowingPageSwipe(at: index)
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
        navigationBar.setNeedsLayout()
    }

    private func configureTitle() {
        let contentView = UIHostingConfiguration {
            ReviewPhotoBrowserTitleView(model: model)
        }
        .margins(.all, 0)
        .makeContentView()
        contentView.backgroundColor = .clear
        contentView.isUserInteractionEnabled = false
        navigationItem.titleView = contentView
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
