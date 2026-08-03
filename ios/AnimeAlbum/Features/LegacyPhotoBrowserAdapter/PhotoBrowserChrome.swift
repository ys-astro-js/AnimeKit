@preconcurrency import JXPhotoBrowser
import CoreImage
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

struct PhotoBrowserTitleContrastPolicy {
    enum ForegroundStyle: Equatable {
        case light
        case dark

        var titleColor: UIColor {
            switch self {
            case .light: .white
            case .dark: .black
            }
        }

        var subtitleColor: UIColor {
            titleColor.withAlphaComponent(0.72)
        }
    }

    private enum LuminanceThreshold {
        static let initialDarkForeground: CGFloat = 0.18
        static let switchToDarkForeground: CGFloat = 0.24
        static let switchToLightForeground: CGFloat = 0.14
    }

    private var sampledStyle: ForegroundStyle?

    mutating func foregroundStyle(
        for luminance: CGFloat
    ) -> ForegroundStyle {
        let style: ForegroundStyle
        switch sampledStyle {
        case .light:
            style = luminance >= LuminanceThreshold.switchToDarkForeground
                ? .dark
                : .light
        case .dark:
            style = luminance <= LuminanceThreshold.switchToLightForeground
                ? .light
                : .dark
        case nil:
            style = luminance >= LuminanceThreshold.initialDarkForeground
                ? .dark
                : .light
        }
        sampledStyle = style
        return style
    }

    mutating func reset() {
        sampledStyle = nil
    }
}

@MainActor
private final class ReviewPhotoBrowserTitleView: UIView {
    private let materialBackground = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemThinMaterial)
    )
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let labels = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)

        titleLabel.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(
            for: .systemFont(ofSize: 15, weight: .semibold)
        )
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.textAlignment = .center

        subtitleLabel.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        )
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.textAlignment = .center

        materialBackground.isHidden = true
        materialBackground.isUserInteractionEnabled = false
        materialBackground.translatesAutoresizingMaskIntoConstraints = false
        materialBackground.layer.cornerCurve = .continuous
        materialBackground.layer.cornerRadius = 22
        materialBackground.clipsToBounds = true
        addSubview(materialBackground)

        labels.axis = .vertical
        labels.alignment = .fill
        labels.spacing = 2
        labels.addArrangedSubview(titleLabel)
        labels.addArrangedSubview(subtitleLabel)
        labels.translatesAutoresizingMaskIntoConstraints = false
        addSubview(labels)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            materialBackground.topAnchor.constraint(equalTo: topAnchor),
            materialBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            materialBackground.trailingAnchor.constraint(equalTo: trailingAnchor),
            materialBackground.bottomAnchor.constraint(equalTo: bottomAnchor),
            labels.centerYAnchor.constraint(equalTo: centerYAnchor),
            labels.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            labels.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .header
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        let labelsSize = labels.systemLayoutSizeFitting(
            UIView.layoutFittingCompressedSize
        )
        return CGSize(width: labelsSize.width + 56, height: 44)
    }

    func setLegacyMaterialVisible(_ visible: Bool) {
        materialBackground.isHidden = !visible
    }

    func update(
        name: String,
        position: String,
        foregroundStyle: PhotoBrowserTitleContrastPolicy.ForegroundStyle
    ) {
        titleLabel.text = name
        subtitleLabel.text = position
        titleLabel.textColor = foregroundStyle.titleColor
        subtitleLabel.textColor = foregroundStyle.subtitleColor
        accessibilityLabel = "\(name), \(position)"
        invalidateIntrinsicContentSize()
    }

    func textRect(in view: UIView) -> CGRect? {
        layoutIfNeeded()
        return [titleLabel, subtitleLabel]
            .filter { !$0.isHidden && $0.alpha > 0.01 && !$0.bounds.isEmpty }
            .map { $0.convert($0.bounds, to: view) }
            .reduce(nil) { partialResult, rect in
                partialResult.map { $0.union(rect) } ?? rect
            }
    }
}

@MainActor
final class ReviewPhotoBrowserChromeOverlay: UIView, @preconcurrency JXPhotoBrowserOverlay {
    private enum ContrastMetrics {
        static let updateDelay: TimeInterval = 0.12
        static let transitionDuration: TimeInterval = 0.2
    }

    private static let contrastContext = CIContext(options: [
        .cacheIntermediates: false,
    ])
    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private let model: ReviewPhotoBrowserChromeModel
    private let scrubberItems: [ReviewPhotoBrowserScrubberItem]
    private let photos: any PhotoThumbnailProviding
    private let onPageChange: (Int) -> Void
    private let navigationBar = UINavigationBar()
    private let navigationItem = UINavigationItem()
    private let titleView = ReviewPhotoBrowserTitleView()
    private let bottomControlsContainer = UIView()
    private let bottomToolbar = UIToolbar()
    private var scrubber: ReviewPhotoBrowserScrubberView?
    private var isScrubberVisible = true
    private var deleteItem: UIBarButtonItem?
    private weak var browser: JXPhotoBrowserViewController?
    private var titleContrastPolicy = PhotoBrowserTitleContrastPolicy()
    private var displayedTitleForegroundStyle:
        PhotoBrowserTitleContrastPolicy.ForegroundStyle = .dark
    private var pendingContrastUpdate: DispatchWorkItem?
    private var lastContrastLayoutSize = CGSize.zero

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
            titleView.setLegacyMaterialVisible(true)
        }
        navigationBar.translatesAutoresizingMaskIntoConstraints = false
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
        navigationItem.titleView = titleView
        navigationBar.setItems([navigationItem], animated: false)

        addSubview(navigationBar)
        configureScrubber(in: browser)
        NSLayoutConstraint.activate([
            navigationBar.topAnchor.constraint(equalTo: browser.view.safeAreaLayoutGuide.topAnchor),
            navigationBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            navigationBar.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        if #available(iOS 26.0, *) {
            configureScrollEdgeEffects(in: browser)
        }
        browser.view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()
        displayedTitleForegroundStyle = defaultTitleForegroundStyle(
            for: browser.traitCollection
        )
        updateTitle(for: model.pageIndex)
        scheduleTitleContrastUpdate()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (overlay: ReviewPhotoBrowserChromeOverlay, _) in
            overlay.titleContrastPolicy.reset()
            overlay.scheduleTitleContrastUpdate()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastContrastLayoutSize else { return }
        lastContrastLayoutSize = bounds.size
        scheduleTitleContrastUpdate()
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
        titleContrastPolicy.reset()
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
            titleContrastPolicy.reset()
        }
        updateTitle(for: index)
        scrubber?.selectItem(at: index, animated: true)
        onPageChange(index)
        scheduleTitleContrastUpdate()
    }

    func scheduleTitleContrastUpdate() {
        pendingContrastUpdate?.cancel()
        let update = DispatchWorkItem { [weak self] in
            self?.updateTitleContrast()
        }
        pendingContrastUpdate = update
        DispatchQueue.main.asyncAfter(
            deadline: .now() + ContrastMetrics.updateDelay,
            execute: update
        )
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
        titleView.update(
            name: model.name,
            position: model.position,
            foregroundStyle: displayedTitleForegroundStyle
        )
        navigationBar.setNeedsLayout()
    }

    private func updateTitleContrast() {
        guard #available(iOS 26.0, *),
              let browser,
              let cell = browser.visibleZoomImageCell(),
              let image = cell.imageView.image else {
            applyDefaultTitleForegroundStyle()
            return
        }
        browser.view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()

        guard let sampleRect = titleTextRect() else {
            applyDefaultTitleForegroundStyle()
            return
        }
        let sampleRectInImageView = navigationBar.convert(
            sampleRect,
            to: cell.imageView
        )
        let visibleImageRect = sampleRectInImageView.intersection(
            cell.imageView.bounds
        )
        let sampleArea = sampleRectInImageView.width
            * sampleRectInImageView.height
        guard sampleArea > 0, !visibleImageRect.isNull else {
            applyDefaultTitleForegroundStyle()
            return
        }

        let imageCoverage = visibleImageRect.width
            * visibleImageRect.height
            / sampleArea
        guard let imageLuminance = Self.averageLuminance(
            of: image,
            imageViewBounds: cell.imageView.bounds,
            visibleRect: visibleImageRect
        ) else {
            applyDefaultTitleForegroundStyle()
            return
        }
        let backgroundColor = UIColor.systemBackground.resolvedColor(
            with: browser.traitCollection
        )
        let backgroundLuminance = Self.relativeLuminance(of: backgroundColor)
        let luminance = imageLuminance * imageCoverage
            + backgroundLuminance * (1 - imageCoverage)
        let style = titleContrastPolicy.foregroundStyle(for: luminance)
        applyDisplayedTitleForegroundStyle(style, animated: true)
    }

    private func applyDefaultTitleForegroundStyle() {
        titleContrastPolicy.reset()
        guard let browser else { return }
        applyDisplayedTitleForegroundStyle(
            defaultTitleForegroundStyle(for: browser.traitCollection),
            animated: true
        )
    }

    private func defaultTitleForegroundStyle(
        for traitCollection: UITraitCollection
    ) -> PhotoBrowserTitleContrastPolicy.ForegroundStyle {
        traitCollection.userInterfaceStyle == .dark ? .light : .dark
    }

    private func applyDisplayedTitleForegroundStyle(
        _ style: PhotoBrowserTitleContrastPolicy.ForegroundStyle,
        animated: Bool
    ) {
        guard displayedTitleForegroundStyle != style else { return }
        displayedTitleForegroundStyle = style
        let changes = {
            self.updateTitle(for: self.model.pageIndex)
        }
        guard animated,
              window != nil,
              !UIAccessibility.isReduceMotionEnabled else {
            changes()
            return
        }
        UIView.transition(
            with: titleView,
            duration: ContrastMetrics.transitionDuration,
            options: [
                .transitionCrossDissolve,
                .beginFromCurrentState,
                .allowAnimatedContent,
            ],
            animations: changes
        )
    }

    private func titleTextRect() -> CGRect? {
        titleView.textRect(in: navigationBar)
    }

    private static func averageLuminance(
        of image: UIImage,
        imageViewBounds: CGRect,
        visibleRect: CGRect
    ) -> CGFloat? {
        guard imageViewBounds.width > 0,
              imageViewBounds.height > 0,
              let inputImage = CIImage(
                image: image,
                options: [.applyOrientationProperty: true]
              ) else {
            return nil
        }
        let extent = inputImage.extent
        let cropRect = CGRect(
            x: extent.minX
                + visibleRect.minX / imageViewBounds.width * extent.width,
            y: extent.maxY
                - visibleRect.maxY / imageViewBounds.height * extent.height,
            width: visibleRect.width / imageViewBounds.width * extent.width,
            height: visibleRect.height / imageViewBounds.height * extent.height
        ).intersection(extent)
        guard !cropRect.isNull,
              let filter = CIFilter(name: "CIAreaAverage") else {
            return nil
        }
        filter.setValue(inputImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: cropRect), forKey: kCIInputExtentKey)
        guard let outputImage = filter.outputImage else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        contrastContext.render(
            outputImage,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: sRGBColorSpace
        )
        return relativeLuminance(
            red: CGFloat(pixel[0]) / 255,
            green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255
        )
    }

    private static func relativeLuminance(of color: UIColor) -> CGFloat {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: nil) else {
            return 0
        }
        return relativeLuminance(red: red, green: green, blue: blue)
    }

    private static func relativeLuminance(
        red: CGFloat,
        green: CGFloat,
        blue: CGFloat
    ) -> CGFloat {
        func linearize(_ component: CGFloat) -> CGFloat {
            component <= 0.04045
                ? component / 12.92
                : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red)
            + 0.7152 * linearize(green)
            + 0.0722 * linearize(blue)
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
