@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

@MainActor
final class ReviewPhotoBrowserChromeModel {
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

    private var titleSurface: some View {
        title.background(.thinMaterial, in: Capsule())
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
        if #available(iOS 26.0, *) {
            updateNativeTitle(for: model.pageIndex)
        } else {
            installLegacyTitle(in: browser)
            configureLegacyNavigationBarAppearance()
        }

        navigationBar.tintColor = .label
        navigationBar.translatesAutoresizingMaskIntoConstraints = false

        let closeItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"),
            style: .plain,
            target: self,
            action: #selector(closeTapped)
        )
        closeItem.accessibilityLabel = "닫기"
        navigationItem.leftBarButtonItem = closeItem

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
        if #available(iOS 26.0, *) {
            updateNativeTitle(for: pageIndex)
        } else {
            titleHostingController?.rootView = makeTitleView(for: pageIndex)
        }
        updateTitleSize()
        navigationBar.setNeedsLayout()
    }

    @available(iOS 26.0, *)
    private func updateNativeTitle(for pageIndex: Int) {
        navigationItem.title = displayedName(for: pageIndex)
        navigationItem.subtitle = displayedPosition(for: pageIndex)
    }

    private func installLegacyTitle(in browser: JXPhotoBrowserViewController) {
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

    private func configureLegacyNavigationBarAppearance() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
    }

    private func makeTitleView(for pageIndex: Int) -> ReviewPhotoBrowserTitleView {
        return ReviewPhotoBrowserTitleView(
            name: displayedName(for: pageIndex),
            position: displayedPosition(for: pageIndex)
        )
    }

    private func displayedName(for pageIndex: Int) -> String {
        model.labels.indices.contains(pageIndex) ? model.labels[pageIndex] : "미등록"
    }

    private func displayedPosition(for pageIndex: Int) -> String {
        let displayedIndex = model.labels.isEmpty
            ? 0
            : min(max(pageIndex + 1, 1), model.labels.count)
        return "\(displayedIndex)/\(model.labels.count)"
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
