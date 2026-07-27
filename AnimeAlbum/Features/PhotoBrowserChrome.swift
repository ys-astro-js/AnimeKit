@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

@MainActor
final class ReviewPhotoBrowserChromeModel {
    var pageIndex = 0
    let labels: [String]
    let subtitles: [String?]
    let actionConfiguration: PhotoBrowserActionConfiguration
    let onBack: () -> Void
    let onAction: (UIBarButtonItem) -> Void

    init(
        labels: [String],
        subtitles: [String?],
        actionConfiguration: PhotoBrowserActionConfiguration,
        onBack: @escaping () -> Void,
        onAction: @escaping (UIBarButtonItem) -> Void
    ) {
        self.labels = labels
        self.subtitles = subtitles
        self.actionConfiguration = actionConfiguration
        self.onBack = onBack
        self.onAction = onAction
    }
}

@MainActor
struct ReviewPhotoBrowserTitleView: View {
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
            title
                .glassEffect(.regular, in: .capsule)
        } else {
            title
                .background(.thinMaterial, in: Capsule())
        }
    }
}

@MainActor
final class ReviewPhotoBrowserTitleContainer: UIView {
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
final class ReviewPhotoBrowserChromeOverlay: UIView, @preconcurrency JXPhotoBrowserOverlay {
    private let model: ReviewPhotoBrowserChromeModel
    private let navigationBar = UINavigationBar()
    private let navigationItem = UINavigationItem()
    private let titleContainer = ReviewPhotoBrowserTitleContainer()
    private var titleHostingController: UIHostingController<ReviewPhotoBrowserTitleView>?
    private weak var browserView: UIView?

    init(
        labels: [String],
        subtitles: [String?],
        actionConfiguration: PhotoBrowserActionConfiguration,
        onBack: @escaping () -> Void,
        onAction: @escaping (UIBarButtonItem) -> Void
    ) {
        model = ReviewPhotoBrowserChromeModel(
            labels: labels,
            subtitles: subtitles,
            actionConfiguration: actionConfiguration,
            onBack: onBack,
            onAction: onAction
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
        configureTitle(in: browser)

        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.tintColor = .label
        navigationBar.translatesAutoresizingMaskIntoConstraints = false

        let backItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"),
            style: .plain,
            target: self,
            action: #selector(backTapped)
        )
        backItem.accessibilityLabel = "뒤로"
        navigationItem.leftBarButtonItem = backItem

        let actionItem: UIBarButtonItem
        if let systemImage = model.actionConfiguration.systemImage {
            actionItem = UIBarButtonItem(
                image: UIImage(systemName: systemImage),
                style: .plain,
                target: self,
                action: #selector(actionTapped(_:))
            )
        } else {
            actionItem = UIBarButtonItem(
                title: model.actionConfiguration.title,
                style: .plain,
                target: self,
                action: #selector(actionTapped(_:))
            )
        }
        actionItem.accessibilityLabel = model.actionConfiguration.title
        navigationItem.rightBarButtonItem = actionItem
        navigationBar.setItems([navigationItem], animated: false)

        addSubview(navigationBar)
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: browser.view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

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

    @objc private func backTapped() {
        model.onBack()
    }

    @objc private func actionTapped(_ sender: UIBarButtonItem) {
        model.onAction(sender)
    }

    private func updateTitle(for pageIndex: Int) {
        model.pageIndex = pageIndex
        titleHostingController?.rootView = makeTitleView(for: pageIndex)
        updateTitleSize()
        navigationBar.setNeedsLayout()
    }

    private func configureTitle(in browser: JXPhotoBrowserViewController) {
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
        navigationItem.titleView = titleContainer
        titleHostingController = host
    }

    private func makeTitleView(for pageIndex: Int) -> ReviewPhotoBrowserTitleView {
        let content = titleContent(for: pageIndex)
        return ReviewPhotoBrowserTitleView(
            name: content.name,
            position: content.position
        )
    }

    private func titleContent(for pageIndex: Int) -> (name: String, position: String) {
        let name = model.labels.indices.contains(pageIndex)
            ? model.labels[pageIndex]
            : "검토 필요"
        let displayedIndex = model.labels.isEmpty
            ? 0
            : min(max(pageIndex + 1, 1), model.labels.count)
        let subtitle = model.subtitles.indices.contains(pageIndex)
            ? model.subtitles[pageIndex]
            : nil
        return (
            name,
            subtitle ?? "\(displayedIndex)/\(model.labels.count)"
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
