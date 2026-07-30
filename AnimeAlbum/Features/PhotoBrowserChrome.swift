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
}

@MainActor
struct ReviewPhotoBrowserActionView: View {
    let configuration: PhotoBrowserActionConfiguration
    let onAction: () -> Void

    @State private var isConfirmationPresented = false

    var body: some View {
        styledButton
            .confirmationDialog(
                "",
                isPresented: $isConfirmationPresented,
                titleVisibility: .hidden
            ) {
                if case let .destructiveConfirmation(_, actionTitle) = configuration.behavior {
                    Button(actionTitle, role: .destructive, action: onAction)
                    Button("취소", role: .cancel) {}
                }
            } message: {
                if case let .destructiveConfirmation(message, _) = configuration.behavior {
                    Text(message)
                }
            }
    }

    @ViewBuilder
    private var styledButton: some View {
        if #available(iOS 26.0, *) {
            actionButton
                .buttonStyle(.glass)
        } else {
            actionButton
                .buttonStyle(.borderless)
        }
    }

    private var actionButton: some View {
        Button {
            switch configuration.behavior {
            case .immediate:
                onAction()
            case .destructiveConfirmation:
                isConfirmationPresented = true
            }
        } label: {
            if let systemImage = configuration.systemImage {
                Label(configuration.title, systemImage: systemImage)
                    .labelStyle(.iconOnly)
            } else {
                Text(configuration.title)
            }
        }
        .tint(.primary)
        .frame(minWidth: 44, minHeight: 44)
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
final class ReviewPhotoBrowserChromeOverlay: UIView, @preconcurrency JXPhotoBrowserOverlay {
    private let model: ReviewPhotoBrowserChromeModel
    private let navigationBar = UINavigationBar()
    private let navigationItem = UINavigationItem()
    private var actionHostingController: UIHostingController<ReviewPhotoBrowserActionView>?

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
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: browser.view.topAnchor),
            leadingAnchor.constraint(equalTo: browser.view.leadingAnchor),
            trailingAnchor.constraint(equalTo: browser.view.trailingAnchor),
            bottomAnchor.constraint(equalTo: browser.view.bottomAnchor)
        ])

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

        let actionHostingController = UIHostingController(
            rootView: ReviewPhotoBrowserActionView(
                configuration: model.actionConfiguration,
                onAction: model.onAction
            )
        )
        actionHostingController.sizingOptions = .intrinsicContentSize
        actionHostingController.view.backgroundColor = .clear
        browser.addChild(actionHostingController)
        let actionItem = UIBarButtonItem(
            customView: actionHostingController.view
        )
        actionItem.accessibilityLabel = model.actionConfiguration.title
        navigationItem.rightBarButtonItem = actionItem
        navigationBar.setItems([navigationItem], animated: false)

        addSubview(navigationBar)
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: browser.view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        actionHostingController.didMove(toParent: browser)
        self.actionHostingController = actionHostingController

        browser.view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()
        configureTitle(for: model.pageIndex)
    }

    func reloadData(numberOfItems: Int, pageIndex: Int) {
        updateTitle(for: pageIndex)
    }

    func didChangedPageIndex(_ index: Int) {
        updateTitle(for: index)
    }

    func show(animated: Bool) {
        let targetAlpha: CGFloat = animated ? 1 : 0
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            alpha = targetAlpha
            return
        }
        UIView.animate(
            withDuration: 0.2,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.alpha = targetAlpha
        }
    }

    func setDismissProgress(_ progress: CGFloat) {
        alpha = 1 - min(max(progress, 0), 1)
    }

    @objc private func backTapped() {
        model.onBack()
    }

    private func updateTitle(for pageIndex: Int) {
        model.pageIndex = pageIndex
        configureTitle(for: pageIndex)
        navigationBar.setNeedsLayout()
    }

    private func configureTitle(for pageIndex: Int) {
        let contentView = UIHostingConfiguration {
            makeTitleView(for: pageIndex)
        }
        .margins(.all, 0)
        .makeContentView()
        contentView.backgroundColor = .clear
        contentView.isUserInteractionEnabled = false
        navigationItem.titleView = contentView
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

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let navigationPoint = convert(point, to: navigationBar)
        return navigationBar.point(inside: navigationPoint, with: event)
    }
}
