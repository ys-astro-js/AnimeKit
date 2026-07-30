@preconcurrency import JXPhotoBrowser
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class ReviewPhotoBrowserChromeModel {
    var pageIndex = 0
    var isVisible = true
    let labels: [String]
    let subtitles: [String?]
    let actionConfiguration: PhotoBrowserActionConfiguration
    let onBack: () -> Void
    let onAction: () -> Void

    init(
        labels: [String],
        subtitles: [String?],
        actionConfiguration: PhotoBrowserActionConfiguration,
        onBack: @escaping () -> Void,
        onAction: @escaping () -> Void
    ) {
        self.labels = labels
        self.subtitles = subtitles
        self.actionConfiguration = actionConfiguration
        self.onBack = onBack
        self.onAction = onAction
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
    private let navigationBar = UINavigationBar()
    private let navigationItem = UINavigationItem()
    private weak var browser: JXPhotoBrowserViewController?

    init(
        labels: [String],
        subtitles: [String?],
        actionConfiguration: PhotoBrowserActionConfiguration,
        onBack: @escaping () -> Void,
        onAction: @escaping () -> Void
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

        let actionItem: UIBarButtonItem
        if let systemImage = model.actionConfiguration.systemImage {
            actionItem = UIBarButtonItem(
                image: UIImage(systemName: systemImage),
                style: .plain,
                target: self,
                action: #selector(actionTapped)
            )
        } else {
            actionItem = UIBarButtonItem(
                title: model.actionConfiguration.title,
                style: .plain,
                target: self,
                action: #selector(actionTapped)
            )
        }
        actionItem.accessibilityLabel = model.actionConfiguration.title
        navigationItem.rightBarButtonItems = [actionItem]
        navigationBar.setItems([navigationItem], animated: false)

        addSubview(navigationBar)
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: browser.view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        browser.view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()
        configureTitle()
    }

    func reloadData(numberOfItems: Int, pageIndex: Int) {
        updateTitle(for: pageIndex)
    }

    func didChangedPageIndex(_ index: Int) {
        updateTitle(for: index)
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
        return navigationBar.point(inside: navigationPoint, with: event)
    }
}
