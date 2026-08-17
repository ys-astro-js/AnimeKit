import QuartzCore
import UIKit

struct ReviewPhotoBrowserScrubberItem: Identifiable {
    let id: UUID
    let assetIdentifier: String
    let accessibilityLabel: String
}

@MainActor
final class ReviewPhotoBrowserScrubberView: UIView {
    private enum Metrics {
        static let height: CGFloat = 52
        static let thumbnailHeight: CGFloat = 44
        static let portraitThumbnailWidth: CGFloat = 30
        static let selectedThumbnailWidth: CGFloat = 44
        static let cornerRadius: CGFloat = 6
        static let standardSpacing: CGFloat = 4
        static let selectedSpacing: CGFloat = 16
        static let edgeFadeWidth: CGFloat = 20
        static let layoutAnimationDuration: TimeInterval = 0.24
    }

    static let preferredHeight = Metrics.height

    static func makeThumbnailRequest(
        assetIdentifier: String,
        displayScale: CGFloat
    ) -> PhotoThumbnailRequest? {
        PhotoThumbnailRequest(
            assetIdentifier: assetIdentifier,
            viewSize: CGSize(
                width: Metrics.thumbnailHeight,
                height: Metrics.thumbnailHeight
            ),
            displayScale: max(displayScale, 1)
        )
    }

    private var items: [ReviewPhotoBrowserScrubberItem]
    private let photos: any PhotoThumbnailProviding
    private let scrubberLayout = ReviewPhotoBrowserScrubberLayout(
        thumbnailHeight: Metrics.thumbnailHeight,
        portraitThumbnailWidth: Metrics.portraitThumbnailWidth,
        selectedThumbnailWidth: Metrics.selectedThumbnailWidth,
        standardSpacing: Metrics.standardSpacing,
        selectedSpacing: Metrics.selectedSpacing
    )
    private lazy var collectionView: UICollectionView = {
        let collectionView = UICollectionView(
            frame: .zero,
            collectionViewLayout: scrubberLayout
        )
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.showsVerticalScrollIndicator = false
        collectionView.alwaysBounceHorizontal = false
        collectionView.decelerationRate = .normal
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        collectionView.register(
            ReviewPhotoBrowserScrubberCell.self,
            forCellWithReuseIdentifier: ReviewPhotoBrowserScrubberCell.reuseIdentifier
        )
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        return collectionView
    }()
    private let edgeFadeMask = CAGradientLayer()
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private var prefetchedRequests: Set<PhotoThumbnailCacheRequest> = []
    private var isFollowingPageSwipe = false
    private var lastBoundsSize = CGSize.zero
    private(set) var selectedIndex = 0
    private(set) var isScrubbing = false
    var onSelectItem: ((Int) -> Void)?

    init(
        items: [ReviewPhotoBrowserScrubberItem],
        photos: any PhotoThumbnailProviding
    ) {
        self.items = items
        self.photos = photos
        super.init(frame: .zero)

        backgroundColor = .clear
        edgeFadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        edgeFadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        edgeFadeMask.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor,
        ]
        layer.mask = edgeFadeMask

        addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        edgeFadeMask.frame = bounds
        let fadeFraction = min(
            0.2,
            Metrics.edgeFadeWidth / max(bounds.width, 1)
        )
        edgeFadeMask.locations = [
            0,
            NSNumber(value: fadeFraction),
            NSNumber(value: 1 - fadeFraction),
            1,
        ]
        guard bounds.size != lastBoundsSize else { return }
        lastBoundsSize = bounds.size
        collectionView.layoutIfNeeded()
        centerSelectedItem()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopPrefetchingAllThumbnails()
        }
    }

    func selectItem(at index: Int, animated: Bool) {
        guard items.indices.contains(index) else { return }
        if finishFollowingPageSwipe(at: index) {
            return
        }
        let previousIndex = selectedIndex
        selectedIndex = index
        scrubberLayout.selectedIndex = index
        updateSelectionTraits(previousIndex: previousIndex, selectedIndex: index)

        guard !isScrubbing else { return }
        animateLayoutChange(animated: animated)
    }

    func followPagePosition(_ position: CGFloat) {
        guard !items.isEmpty else { return }
        if !isFollowingPageSwipe {
            if isScrubbing {
                collectionView.stopScrollingAndZooming()
                setScrubbing(false, animated: false)
            }
            isFollowingPageSwipe = true
        }
        scrubberLayout.pageTransitionPosition = position
        collectionView.layoutIfNeeded()
        guard let offset = scrubberLayout.centeredContentOffset(
            forContinuousPosition: position
        ) else { return }
        collectionView.setContentOffset(offset, animated: false)
    }

    @discardableResult
    func finishFollowingPageSwipe(at index: Int) -> Bool {
        guard isFollowingPageSwipe, items.indices.contains(index) else {
            return false
        }
        isFollowingPageSwipe = false
        scrubberLayout.pageTransitionPosition = CGFloat(index)
        UIView.performWithoutAnimation {
            collectionView.layoutIfNeeded()
            if let offset = scrubberLayout.centeredContentOffset(
                forContinuousPosition: CGFloat(index)
            ) {
                collectionView.setContentOffset(offset, animated: false)
            }
        }
        let previousIndex = selectedIndex
        selectedIndex = index
        scrubberLayout.selectedIndex = index
        scrubberLayout.pageTransitionPosition = nil
        updateSelectionTraits(previousIndex: previousIndex, selectedIndex: index)
        animateLayoutChange(animated: false)
        return true
    }

    func removeItems(at indices: IndexSet) {
        guard indices.allSatisfy(items.indices.contains) else {
            assertionFailure("사진 스크러버와 제거 대상이 일치하지 않습니다.")
            return
        }
        stopPrefetchingAllThumbnails()
        for index in indices.reversed() {
            items.remove(at: index)
        }
        selectedIndex = items.isEmpty
            ? 0
            : min(selectedIndex, items.count - 1)
        scrubberLayout.selectedIndex = selectedIndex
        collectionView.reloadData()
    }

    func cancelVisibleLoadTasks() {
        collectionView.visibleCells
            .compactMap { $0 as? ReviewPhotoBrowserScrubberCell }
            .forEach { $0.cancelLoading() }
    }

    func reloadVisibleThumbnails() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath)
                    as? ReviewPhotoBrowserScrubberCell,
                  items.indices.contains(indexPath.item),
                  let request = thumbnailRequest(at: indexPath.item) else {
                continue
            }
            let item = items[indexPath.item]
            cell.cancelLoading()
            cell.loadTask = Task { [weak cell, photos] in
                let image = await photos.thumbnail(
                    for: request.assetIdentifier,
                    size: request.size
                )
                guard !Task.isCancelled,
                      cell?.representedItemID == item.id,
                      let image else { return }
                cell?.setImage(image)
            }
        }
    }

    private func setScrubbing(_ scrubbing: Bool, animated: Bool = true) {
        guard isScrubbing != scrubbing else { return }
        isScrubbing = scrubbing
        scrubberLayout.isScrubbing = scrubbing
        if scrubbing {
            selectionFeedback.prepare()
        }
        animateLayoutChange(animated: animated)
    }

    private func animateLayoutChange(animated: Bool) {
        scrubberLayout.invalidateLayout()
        let changes = {
            self.collectionView.layoutIfNeeded()
            self.centerSelectedItem()
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            UIView.performWithoutAnimation(changes)
            return
        }
        UIView.animate(
            withDuration: Metrics.layoutAnimationDuration,
            delay: 0,
            options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut],
            animations: changes
        )
    }

    private func centerSelectedItem() {
        guard let offset = scrubberLayout.centeredContentOffset(
            for: selectedIndex
        ) else { return }
        collectionView.setContentOffset(offset, animated: false)
    }

    private func selectCenteredItemIfNeeded() {
        guard isScrubbing,
              !isFollowingPageSwipe,
              let index = scrubberLayout.indexNearestVisibleCenter(
                contentOffset: collectionView.contentOffset
              ),
              index != selectedIndex else { return }

        let previousIndex = selectedIndex
        selectedIndex = index
        scrubberLayout.selectedIndex = index
        updateSelectionTraits(previousIndex: previousIndex, selectedIndex: index)
        selectionFeedback.selectionChanged()
        selectionFeedback.prepare()
        onSelectItem?(index)
    }

    private func updateSelectionTraits(
        previousIndex: Int,
        selectedIndex: Int
    ) {
        if let previousCell = collectionView.cellForItem(
            at: IndexPath(item: previousIndex, section: 0)
        ) as? ReviewPhotoBrowserScrubberCell {
            previousCell.setCurrent(false)
        }
        if let selectedCell = collectionView.cellForItem(
            at: IndexPath(item: selectedIndex, section: 0)
        ) as? ReviewPhotoBrowserScrubberCell {
            selectedCell.setCurrent(true)
        }
    }

    private func thumbnailRequest(at index: Int) -> PhotoThumbnailRequest? {
        guard items.indices.contains(index) else { return nil }
        return Self.makeThumbnailRequest(
            assetIdentifier: items[index].assetIdentifier,
            displayScale: traitCollection.displayScale
        )
    }

    private func startPrefetchingThumbnails(at indexPaths: [IndexPath]) {
        let requests = Set(indexPaths.compactMap {
            thumbnailRequest(at: $0.item)?.cacheRequest
        })
        let addedRequests = requests.subtracting(prefetchedRequests)
        guard !addedRequests.isEmpty else { return }
        prefetchedRequests.formUnion(addedRequests)
        Task { [photos] in
            await photos.startCachingThumbnails(Array(addedRequests))
        }
    }

    private func stopPrefetchingThumbnails(at indexPaths: [IndexPath]) {
        let requests = Set(indexPaths.compactMap {
            thumbnailRequest(at: $0.item)?.cacheRequest
        })
        let removedRequests = requests.intersection(prefetchedRequests)
        guard !removedRequests.isEmpty else { return }
        prefetchedRequests.subtract(removedRequests)
        Task { [photos] in
            await photos.stopCachingThumbnails(Array(removedRequests))
        }
    }

    private func stopPrefetchingAllThumbnails() {
        guard !prefetchedRequests.isEmpty else { return }
        let requests = prefetchedRequests
        prefetchedRequests.removeAll()
        Task { [photos] in
            await photos.stopCachingThumbnails(Array(requests))
        }
    }
}

extension ReviewPhotoBrowserScrubberView:
    UICollectionViewDataSource,
    UICollectionViewDelegate,
    UICollectionViewDataSourcePrefetching
{
    func collectionView(
        _ collectionView: UICollectionView,
        numberOfItemsInSection section: Int
    ) -> Int {
        items.count
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: ReviewPhotoBrowserScrubberCell.reuseIdentifier,
            for: indexPath
        ) as? ReviewPhotoBrowserScrubberCell,
              items.indices.contains(indexPath.item) else {
            return UICollectionViewCell()
        }

        let item = items[indexPath.item]
        cell.configure(
            itemID: item.id,
            accessibilityLabel: item.accessibilityLabel,
            isCurrent: indexPath.item == selectedIndex,
            cornerRadius: Metrics.cornerRadius
        )
        guard let request = thumbnailRequest(at: indexPath.item) else {
            return cell
        }
        cell.loadTask = Task { [weak cell, photos] in
            let image = await photos.thumbnail(
                for: request.assetIdentifier,
                size: request.size
            )
            guard !Task.isCancelled,
                  cell?.representedItemID == item.id else { return }
            if let image {
                cell?.setImage(image)
            }
        }
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView,
        didSelectItemAt indexPath: IndexPath
    ) {
        guard items.indices.contains(indexPath.item),
              indexPath.item != selectedIndex else { return }
        let previousIndex = selectedIndex
        selectedIndex = indexPath.item
        scrubberLayout.selectedIndex = selectedIndex
        updateSelectionTraits(
            previousIndex: previousIndex,
            selectedIndex: selectedIndex
        )
        selectionFeedback.selectionChanged()
        onSelectItem?(selectedIndex)
        animateLayoutChange(animated: true)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        didEndDisplaying cell: UICollectionViewCell,
        forItemAt indexPath: IndexPath
    ) {
        (cell as? ReviewPhotoBrowserScrubberCell)?.cancelLoading()
    }

    func collectionView(
        _ collectionView: UICollectionView,
        prefetchItemsAt indexPaths: [IndexPath]
    ) {
        startPrefetchingThumbnails(at: indexPaths)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        cancelPrefetchingForItemsAt indexPaths: [IndexPath]
    ) {
        stopPrefetchingThumbnails(at: indexPaths)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        setScrubbing(true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        selectCenteredItemIfNeeded()
    }

    func scrollViewDidEndDragging(
        _ scrollView: UIScrollView,
        willDecelerate decelerate: Bool
    ) {
        if !decelerate {
            setScrubbing(false)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        selectCenteredItemIfNeeded()
        setScrubbing(false)
    }
}

@MainActor
private final class ReviewPhotoBrowserScrubberCell: UICollectionViewCell {
    static let reuseIdentifier = "ReviewPhotoBrowserScrubberCell"

    private let imageView = UIImageView()
    private(set) var representedItemID: UUID?
    var loadTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        loadTask?.cancel()
        loadTask = nil
        representedItemID = nil
        imageView.image = nil
        accessibilityLabel = nil
        accessibilityTraits = [.button]
        super.prepareForReuse()
    }

    func configure(
        itemID: UUID,
        accessibilityLabel: String,
        isCurrent: Bool,
        cornerRadius: CGFloat
    ) {
        loadTask?.cancel()
        loadTask = nil
        representedItemID = itemID
        imageView.image = nil
        imageView.layer.cornerRadius = cornerRadius
        self.accessibilityLabel = accessibilityLabel
        setCurrent(isCurrent)
    }

    func setImage(_ image: UIImage?) {
        imageView.image = image
    }

    func cancelLoading() {
        loadTask?.cancel()
        loadTask = nil
    }

    func setCurrent(_ isCurrent: Bool) {
        accessibilityTraits = isCurrent
            ? [.button, .selected]
            : [.button]
    }
}

@MainActor
private final class ReviewPhotoBrowserScrubberLayout: UICollectionViewLayout {
    private let thumbnailHeight: CGFloat
    private let portraitThumbnailWidth: CGFloat
    private let selectedThumbnailWidth: CGFloat
    private let standardSpacing: CGFloat
    private let selectedSpacing: CGFloat
    private var attributes: [UICollectionViewLayoutAttributes] = []
    private var itemCenters: [CGFloat] = []
    private var contentSize = CGSize.zero

    var selectedIndex = 0 {
        didSet {
            if oldValue != selectedIndex, !isScrubbing {
                invalidateLayout()
            }
        }
    }
    var isScrubbing = false {
        didSet {
            if oldValue != isScrubbing {
                invalidateLayout()
            }
        }
    }
    var pageTransitionPosition: CGFloat? {
        didSet {
            if oldValue != pageTransitionPosition {
                invalidateLayout()
            }
        }
    }

    init(
        thumbnailHeight: CGFloat,
        portraitThumbnailWidth: CGFloat,
        selectedThumbnailWidth: CGFloat,
        standardSpacing: CGFloat,
        selectedSpacing: CGFloat
    ) {
        self.thumbnailHeight = thumbnailHeight
        self.portraitThumbnailWidth = portraitThumbnailWidth
        self.selectedThumbnailWidth = selectedThumbnailWidth
        self.standardSpacing = standardSpacing
        self.selectedSpacing = selectedSpacing
        super.init()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var collectionViewContentSize: CGSize {
        contentSize
    }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        let itemCount = collectionView.numberOfItems(inSection: 0)
        guard itemCount > 0, collectionView.bounds.width > 0 else {
            attributes = []
            itemCenters = []
            contentSize = collectionView.bounds.size
            return
        }

        let viewportWidth = collectionView.bounds.width
        let viewportHeight = collectionView.bounds.height
        let safeSelectedIndex = min(max(selectedIndex, 0), itemCount - 1)
        let standardStride = portraitThumbnailWidth + standardSpacing
        let selectedExpansion = selectedSpacing - standardSpacing
            + (selectedThumbnailWidth - portraitThumbnailWidth) / 2
        let selectedCenterX = viewportWidth / 2
            + selectedExpansion
            + CGFloat(safeSelectedIndex) * standardStride
        let widths = (0..<itemCount).map {
            itemWidth(
                at: $0,
                selectedIndex: safeSelectedIndex,
                itemCount: itemCount
            )
        }
        var nextAttributes: [UICollectionViewLayoutAttributes] = []
        var nextCenters = Array(repeating: CGFloat.zero, count: itemCount)
        nextAttributes.reserveCapacity(itemCount)
        nextCenters[safeSelectedIndex] = selectedCenterX
        if safeSelectedIndex > 0 {
            for index in stride(
                from: safeSelectedIndex - 1,
                through: 0,
                by: -1
            ) {
                nextCenters[index] = nextCenters[index + 1]
                    - widths[index + 1] / 2
                    - spacing(
                        before: index + 1,
                        selectedIndex: safeSelectedIndex,
                        itemCount: itemCount
                    )
                    - widths[index] / 2
            }
        }
        if safeSelectedIndex < itemCount - 1 {
            for index in (safeSelectedIndex + 1)..<itemCount {
                nextCenters[index] = nextCenters[index - 1]
                    + widths[index - 1] / 2
                    + spacing(
                        before: index,
                        selectedIndex: safeSelectedIndex,
                        itemCount: itemCount
                    )
                    + widths[index] / 2
            }
        }

        for index in 0..<itemCount {
            let width = widths[index]
            let layoutAttributes = UICollectionViewLayoutAttributes(
                forCellWith: IndexPath(item: index, section: 0)
            )
            layoutAttributes.frame = CGRect(
                x: nextCenters[index] - width / 2,
                y: (viewportHeight - thumbnailHeight) / 2,
                width: width,
                height: thumbnailHeight
            )
            nextAttributes.append(layoutAttributes)
        }

        attributes = nextAttributes
        itemCenters = nextCenters
        let lastCenterX = nextCenters.last ?? viewportWidth / 2
        contentSize = CGSize(
            width: lastCenterX + viewportWidth / 2,
            height: viewportHeight
        )
    }

    override func layoutAttributesForElements(
        in rect: CGRect
    ) -> [UICollectionViewLayoutAttributes]? {
        guard !attributes.isEmpty else { return [] }

        var lowerBound = 0
        var upperBound = attributes.count
        while lowerBound < upperBound {
            let midpoint = (lowerBound + upperBound) / 2
            if attributes[midpoint].frame.maxX < rect.minX {
                lowerBound = midpoint + 1
            } else {
                upperBound = midpoint
            }
        }
        let firstVisibleIndex = lowerBound

        lowerBound = firstVisibleIndex
        upperBound = attributes.count
        while lowerBound < upperBound {
            let midpoint = (lowerBound + upperBound) / 2
            if attributes[midpoint].frame.minX <= rect.maxX {
                lowerBound = midpoint + 1
            } else {
                upperBound = midpoint
            }
        }
        guard firstVisibleIndex < lowerBound else { return [] }
        return Array(attributes[firstVisibleIndex..<lowerBound])
    }

    override func layoutAttributesForItem(
        at indexPath: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        guard attributes.indices.contains(indexPath.item) else { return nil }
        return attributes[indexPath.item]
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        guard let collectionView else { return false }
        return collectionView.bounds.size != newBounds.size
    }

    override func targetContentOffset(
        forProposedContentOffset proposedContentOffset: CGPoint,
        withScrollingVelocity velocity: CGPoint
    ) -> CGPoint {
        snappedContentOffset(for: proposedContentOffset)
    }

    func snappedContentOffset(for proposedContentOffset: CGPoint) -> CGPoint {
        guard let index = indexNearestVisibleCenter(
            contentOffset: proposedContentOffset
        ) else { return proposedContentOffset }
        return centeredContentOffset(for: index) ?? proposedContentOffset
    }

    func centeredContentOffset(for index: Int) -> CGPoint? {
        guard let collectionView, itemCenters.indices.contains(index) else {
            return nil
        }
        let maximumOffset = max(
            0,
            contentSize.width - collectionView.bounds.width
        )
        let offset = itemCenters[index] - collectionView.bounds.width / 2
        return CGPoint(x: min(max(offset, 0), maximumOffset), y: 0)
    }

    func centeredContentOffset(
        forContinuousPosition position: CGFloat
    ) -> CGPoint? {
        guard let collectionView, !itemCenters.isEmpty else { return nil }
        let clampedPosition = min(
            max(position, 0),
            CGFloat(itemCenters.count - 1)
        )
        let lowerIndex = Int(floor(clampedPosition))
        let upperIndex = min(lowerIndex + 1, itemCenters.count - 1)
        let progress = clampedPosition - CGFloat(lowerIndex)
        let centerX = itemCenters[lowerIndex]
            + (itemCenters[upperIndex] - itemCenters[lowerIndex]) * progress
        let maximumOffset = max(
            0,
            contentSize.width - collectionView.bounds.width
        )
        let offset = centerX - collectionView.bounds.width / 2
        return CGPoint(x: min(max(offset, 0), maximumOffset), y: 0)
    }

    func indexNearestVisibleCenter(contentOffset: CGPoint) -> Int? {
        guard let collectionView, !itemCenters.isEmpty else { return nil }
        let visibleCenterX = contentOffset.x + collectionView.bounds.width / 2
        var lowerBound = 0
        var upperBound = itemCenters.count
        while lowerBound < upperBound {
            let midpoint = (lowerBound + upperBound) / 2
            if itemCenters[midpoint] < visibleCenterX {
                lowerBound = midpoint + 1
            } else {
                upperBound = midpoint
            }
        }
        if lowerBound == 0 { return 0 }
        if lowerBound == itemCenters.count { return itemCenters.count - 1 }
        let previousIndex = lowerBound - 1
        return visibleCenterX - itemCenters[previousIndex]
            <= itemCenters[lowerBound] - visibleCenterX
            ? previousIndex
            : lowerBound
    }

    private func itemWidth(
        at index: Int,
        selectedIndex: Int,
        itemCount: Int
    ) -> CGFloat {
        if let pageTransitionPosition, !isScrubbing {
            let position = min(
                max(pageTransitionPosition, 0),
                CGFloat(itemCount - 1)
            )
            let lowerIndex = Int(floor(position))
            let upperIndex = min(lowerIndex + 1, itemCount - 1)
            guard lowerIndex != upperIndex else {
                return index == lowerIndex
                    ? selectedThumbnailWidth
                    : portraitThumbnailWidth
            }
            let progress = position - CGFloat(lowerIndex)
            if index == lowerIndex {
                return selectedThumbnailWidth
                    + (portraitThumbnailWidth - selectedThumbnailWidth)
                    * progress
            }
            if index == upperIndex {
                return portraitThumbnailWidth
                    + (selectedThumbnailWidth - portraitThumbnailWidth)
                    * progress
            }
            return portraitThumbnailWidth
        }
        return !isScrubbing && index == selectedIndex
            ? selectedThumbnailWidth
            : portraitThumbnailWidth
    }

    private func spacing(
        before index: Int,
        selectedIndex: Int,
        itemCount: Int
    ) -> CGFloat {
        guard !isScrubbing else { return standardSpacing }
        if let pageTransitionPosition {
            let position = min(
                max(pageTransitionPosition, 0),
                CGFloat(itemCount - 1)
            )
            let lowerIndex = Int(floor(position))
            let upperIndex = min(lowerIndex + 1, itemCount - 1)
            guard lowerIndex != upperIndex else {
                return index == lowerIndex || index - 1 == lowerIndex
                    ? selectedSpacing
                    : standardSpacing
            }
            let progress = position - CGFloat(lowerIndex)
            if index == lowerIndex {
                return selectedSpacing
                    + (standardSpacing - selectedSpacing) * progress
            }
            if index == upperIndex {
                return selectedSpacing
            }
            if index == upperIndex + 1 {
                return standardSpacing
                    + (selectedSpacing - standardSpacing) * progress
            }
            return standardSpacing
        }
        return index == selectedIndex || index - 1 == selectedIndex
            ? selectedSpacing
            : standardSpacing
    }
}
