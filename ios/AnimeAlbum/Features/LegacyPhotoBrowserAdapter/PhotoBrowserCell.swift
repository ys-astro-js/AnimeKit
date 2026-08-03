@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

enum CharacterAnnotationStyle {
    static let cornerRadius: CGFloat = 4
    static let lineWidth: CGFloat = 3
    static let shadowOpacity: Float = 0.28
    static let shadowRadius: CGFloat = 2
    static let shadowOffset = CGSize(width: 0, height: 1)
    static let labelHorizontalPadding: CGFloat = 8
    static let labelVerticalPadding: CGFloat = 4
    static let labelCenterOffset: CGFloat = 15

    static func uiColor(isRegistered: Bool) -> UIColor {
        isRegistered ? .systemYellow : .white
    }

    static func color(isRegistered: Bool) -> Color {
        Color(uiColor: uiColor(isRegistered: isRegistered))
    }

    static func cornerPath(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        let cornerLength = min(20, min(rect.width, rect.height) / 2)
        let radius = min(cornerRadius, cornerLength / 2)

        path.move(to: CGPoint(x: rect.minX, y: rect.minY + cornerLength))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + cornerLength, y: rect.minY))

        path.move(to: CGPoint(x: rect.maxX - cornerLength, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cornerLength))

        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - cornerLength))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - cornerLength, y: rect.maxY))

        path.move(to: CGPoint(x: rect.minX + cornerLength, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cornerLength))

        return path
    }
}

struct RoundedBoundingBoxCorners: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CharacterAnnotationStyle.cornerPath(in: rect))
    }
}

@MainActor
private final class ReviewPhotoAnnotationLabel: UILabel {
    private var textInsets: UIEdgeInsets {
        return UIEdgeInsets(
            top: CharacterAnnotationStyle.labelVerticalPadding,
            left: CharacterAnnotationStyle.labelHorizontalPadding,
            bottom: CharacterAnnotationStyle.labelVerticalPadding,
            right: CharacterAnnotationStyle.labelHorizontalPadding
        )
    }

    static var preferredFont: UIFont {
        let font = UIFont.preferredFont(forTextStyle: .caption1)
        guard let descriptor = font.fontDescriptor.withSymbolicTraits(.traitBold) else {
            return font
        }
        return UIFont(descriptor: descriptor, size: 0)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let insets = textInsets
        let availableSize = CGSize(
            width: max(0, size.width - insets.left - insets.right),
            height: max(0, size.height - insets.top - insets.bottom)
        )
        let textSize = super.sizeThatFits(availableSize)
        return CGSize(
            width: textSize.width + insets.left + insets.right,
            height: textSize.height + insets.top + insets.bottom
        )
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: textInsets))
    }
}

@MainActor
struct ReviewPhotoBrowserZoomViewport {
    let relativeZoomScale: CGFloat
    let normalizedCenter: CGPoint
}

@MainActor
final class ReviewPhotoBrowserCell: JXZoomImageCell {
    static let reviewReuseIdentifier = "ReviewPhotoBrowserCell"
    private static let preferredDoubleTapZoomScale: CGFloat = 2
    private(set) var representedItemID: UUID?
    var loadTask: Task<Void, Never>?
    var onSingleTap: (() -> Void)?
    var onZoomStateChanged: ((Bool) -> Void)?
    var onViewportChanged: (() -> Void)?

    private let highlightedOutline = CAShapeLayer()
    private let otherOutline = CAShapeLayer()
    private var labelViews: [ReviewPhotoAnnotationLabel] = []
    private var heads: [HeadDetection] = []
    private var highlightedCharacterID: UInt64?
    private var areAnnotationsVisible = true
    private var pendingZoomViewport: ReviewPhotoBrowserZoomViewport?

    override init(frame: CGRect) {
        super.init(frame: frame)
        doubleTapZoomScale = Self.preferredDoubleTapZoomScale
        configureOutlineLayer(
            highlightedOutline,
            color: CharacterAnnotationStyle.uiColor(isRegistered: true)
        )
        configureOutlineLayer(
            otherOutline,
            color: CharacterAnnotationStyle.uiColor(isRegistered: false)
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        loadTask?.cancel()
        loadTask = nil
        representedItemID = nil
        onSingleTap = nil
        onZoomStateChanged = nil
        onViewportChanged = nil
        heads = []
        highlightedCharacterID = nil
        pendingZoomViewport = nil
        highlightedOutline.path = nil
        otherOutline.path = nil
        labelViews.forEach { $0.isHidden = true }
        super.prepareForReuse()
    }

    override func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        onSingleTap?()
    }

    override func scrollViewDidZoom(_ scrollView: UIScrollView) {
        super.scrollViewDidZoom(scrollView)
        notifyZoomStateChanged()
        onViewportChanged?()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onViewportChanged?()
    }

    override func scrollViewDidEndZooming(
        _ scrollView: UIScrollView,
        with view: UIView?,
        atScale scale: CGFloat
    ) {
        super.scrollViewDidEndZooming(scrollView, with: view, atScale: scale)
        notifyZoomStateChanged()
        onViewportChanged?()
    }

    private func notifyZoomStateChanged() {
        let isZoomed = scrollView.zoomScale
            > scrollView.minimumZoomScale + 0.01
        onZoomStateChanged?(isZoomed)
    }

    func captureZoomViewport() -> ReviewPhotoBrowserZoomViewport? {
        if let pendingZoomViewport {
            return pendingZoomViewport
        }
        guard imageView.bounds.width > 0,
              imageView.bounds.height > 0,
              scrollView.bounds.width > 0,
              scrollView.bounds.height > 0 else {
            return nil
        }
        let visibleCenter = CGPoint(
            x: scrollView.bounds.midX,
            y: scrollView.bounds.midY
        )
        let imageCenter = imageView.convert(visibleCenter, from: scrollView)
        let normalizedCenter = CGPoint(
            x: min(max(imageCenter.x / imageView.bounds.width, 0), 1),
            y: min(max(imageCenter.y / imageView.bounds.height, 0), 1)
        )
        let minimumScale = max(scrollView.minimumZoomScale, 0.0001)
        return ReviewPhotoBrowserZoomViewport(
            relativeZoomScale: scrollView.zoomScale / minimumScale,
            normalizedCenter: normalizedCenter
        )
    }

    func restoreZoomViewport(_ viewport: ReviewPhotoBrowserZoomViewport) {
        pendingZoomViewport = viewport
        setNeedsLayout()
    }

    func configure(
        itemID: UUID,
        heads: [HeadDetection],
        highlightedCharacterID: UInt64?,
        characterLabelsByID: [UInt64: String]
    ) {
        representedItemID = itemID
        self.heads = heads
        self.highlightedCharacterID = highlightedCharacterID
        let distinctCharacterIDs = Set(heads.compactMap(\.characterID))
        let shouldShowLabels = distinctCharacterIDs.count > 1
        ensureLabelViewCount(heads.count)
        for index in labelViews.indices {
            guard heads.indices.contains(index),
                  shouldShowLabels,
                  let characterID = heads[index].characterID,
                  let label = characterLabelsByID[characterID] else {
                labelViews[index].isHidden = true
                continue
            }
            let isHighlighted = isHighlighted(heads[index])
            labelViews[index].isHidden = false
            labelViews[index].alpha = areAnnotationsVisible ? 1 : 0
            labelViews[index].text = label
            labelViews[index].backgroundColor = CharacterAnnotationStyle.uiColor(
                isRegistered: isHighlighted
            )
        }
        if heads.isEmpty {
            highlightedOutline.path = nil
            otherOutline.path = nil
        }
        setNeedsLayout()
    }

    func setAnnotationsVisible(_ visible: Bool, animated: Bool) {
        areAnnotationsVisible = visible
        let changes = {
            self.highlightedOutline.opacity = visible ? 1 : 0
            self.otherOutline.opacity = visible ? 1 : 0
            self.labelViews.forEach { $0.alpha = visible ? 1 : 0 }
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

    override func layoutSubviews() {
        super.layoutSubviews()
        applyPendingZoomViewportIfPossible()
        guard !heads.isEmpty else { return }
        let bounds = imageView.bounds
        let highlightedPath = CGMutablePath()
        let otherPath = CGMutablePath()
        for (index, head) in heads.enumerated() {
            let box = head.box
            let rect = CGRect(
                x: CGFloat(box.minX) * bounds.width,
                y: CGFloat(box.minY) * bounds.height,
                width: CGFloat(box.maxX - box.minX) * bounds.width,
                height: CGFloat(box.maxY - box.minY) * bounds.height
            ).intersection(bounds)
            let path = CharacterAnnotationStyle.cornerPath(in: rect)
            if isHighlighted(head) {
                highlightedPath.addPath(path)
            } else {
                otherPath.addPath(path)
            }
            let labelView = labelViews[index]
            let availableFrame = bounds.inset(by: imageView.layoutMargins)
            let labelSize = labelView.sizeThatFits(
                CGSize(
                    width: availableFrame.width,
                    height: .greatestFiniteMagnitude
                )
            )
            let width = min(ceil(labelSize.width), availableFrame.width)
            let height = min(ceil(labelSize.height), availableFrame.height)
            let x = min(
                max(rect.midX, availableFrame.minX + width / 2),
                max(availableFrame.minX + width / 2, availableFrame.maxX - width / 2)
            )
            let y = min(
                rect.maxY + CharacterAnnotationStyle.labelCenterOffset,
                max(availableFrame.minY + height / 2, availableFrame.maxY - height / 2)
            )
            labelView.frame = CGRect(
                x: x - width / 2,
                y: y - height / 2,
                width: width,
                height: height
            )
        }
        highlightedOutline.path = highlightedPath
        otherOutline.path = otherPath
    }

    private func applyPendingZoomViewportIfPossible() {
        guard let viewport = pendingZoomViewport,
              imageView.image != nil,
              imageView.bounds.width > 0,
              imageView.bounds.height > 0,
              scrollView.bounds.width > 0,
              scrollView.bounds.height > 0 else {
            return
        }
        pendingZoomViewport = nil

        let targetScale = min(
            max(
                scrollView.minimumZoomScale * viewport.relativeZoomScale,
                scrollView.minimumZoomScale
            ),
            scrollView.maximumZoomScale
        )
        scrollView.setZoomScale(targetScale, animated: false)

        let targetPoint = CGPoint(
            x: imageView.bounds.width * viewport.normalizedCenter.x,
            y: imageView.bounds.height * viewport.normalizedCenter.y
        )
        let targetPointInScrollView = imageView.convert(
            targetPoint,
            to: scrollView
        )
        let rawOffset = CGPoint(
            x: targetPointInScrollView.x - scrollView.bounds.width / 2,
            y: targetPointInScrollView.y - scrollView.bounds.height / 2
        )
        let inset = scrollView.adjustedContentInset
        let minimumOffset = CGPoint(x: -inset.left, y: -inset.top)
        let maximumOffset = CGPoint(
            x: max(
                minimumOffset.x,
                scrollView.contentSize.width - scrollView.bounds.width
                    + inset.right
            ),
            y: max(
                minimumOffset.y,
                scrollView.contentSize.height - scrollView.bounds.height
                    + inset.bottom
            )
        )
        scrollView.contentOffset = CGPoint(
            x: min(max(rawOffset.x, minimumOffset.x), maximumOffset.x),
            y: min(max(rawOffset.y, minimumOffset.y), maximumOffset.y)
        )
    }

    private func isHighlighted(_ head: HeadDetection) -> Bool {
        guard let highlightedCharacterID else {
            return head.characterID != nil
        }
        return head.characterID == highlightedCharacterID
    }

    private func configureOutlineLayer(
        _ layer: CAShapeLayer,
        color: UIColor
    ) {
        layer.fillColor = UIColor.clear.cgColor
        layer.strokeColor = color.cgColor
        layer.lineWidth = CharacterAnnotationStyle.lineWidth
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = CharacterAnnotationStyle.shadowOpacity
        layer.shadowRadius = CharacterAnnotationStyle.shadowRadius
        layer.shadowOffset = CharacterAnnotationStyle.shadowOffset
        imageView.layer.addSublayer(layer)
    }

    private func ensureLabelViewCount(_ count: Int) {
        while labelViews.count < count {
            let labelView = ReviewPhotoAnnotationLabel()
            labelView.font = ReviewPhotoAnnotationLabel.preferredFont
            labelView.adjustsFontForContentSizeCategory = true
            labelView.textColor = .black
            labelView.textAlignment = .center
            labelView.numberOfLines = 1
            labelView.lineBreakMode = .byTruncatingTail
            labelView.layer.cornerRadius = CharacterAnnotationStyle.cornerRadius
            labelView.clipsToBounds = true
            imageView.addSubview(labelView)
            labelViews.append(labelView)
        }
    }
}
