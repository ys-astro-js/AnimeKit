@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

@MainActor
final class ReviewPhotoBrowserCell: JXZoomImageCell {
    static let reviewReuseIdentifier = "ReviewPhotoBrowserCell"
    var loadTask: Task<Void, Never>?

    private let outline = CAShapeLayer()
    private var labelViews: [UILabel] = []
    private var changeButtons: [UIButton] = []
    private var heads: [HeadDetection] = []
    private var onChange: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.isUserInteractionEnabled = true
        singleTapGesture.isEnabled = false
        outline.fillColor = UIColor.clear.cgColor
        outline.strokeColor = UIColor.systemYellow.cgColor
        outline.lineWidth = 3
        imageView.layer.addSublayer(outline)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        loadTask?.cancel()
        loadTask = nil
        heads = []
        onChange = nil
        outline.path = nil
        labelViews.forEach { $0.isHidden = true }
        changeButtons.forEach { $0.isHidden = true }
        super.prepareForReuse()
    }

    func configure(
        heads: [HeadDetection],
        label: String,
        onChange: @escaping () -> Void
    ) {
        self.heads = heads
        self.onChange = onChange
        ensureAnnotationViewCount(heads.count)
        for index in labelViews.indices {
            let isVisible = heads.indices.contains(index)
            labelViews[index].isHidden = !isVisible
            changeButtons[index].isHidden = !isVisible
            guard isVisible else { continue }
            labelViews[index].text = label
            labelViews[index].backgroundColor = heads[index].characterID == nil
                ? UIColor.systemOrange.withAlphaComponent(0.9)
                : UIColor.systemGreen.withAlphaComponent(0.9)
        }
        if heads.isEmpty { outline.path = nil }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !heads.isEmpty else { return }
        let bounds = imageView.bounds
        let outlinePath = UIBezierPath()
        for (index, head) in heads.enumerated() {
            let box = head.box
            let rect = CGRect(
                x: CGFloat(box.minX) * bounds.width,
                y: CGFloat(box.minY) * bounds.height,
                width: CGFloat(box.maxX - box.minX) * bounds.width,
                height: CGFloat(box.maxY - box.minY) * bounds.height
            ).intersection(bounds)
            outlinePath.append(
                UIBezierPath(roundedRect: rect, cornerRadius: 4)
            )
            changeButtons[index].frame = rect
            let labelView = labelViews[index]
            let labelSize = labelView.sizeThatFits(
                CGSize(width: 130, height: 24)
            )
            let width = min(max(labelSize.width + 16, 52), 130)
            let x = min(
                max(rect.midX - width / 2, 0),
                max(0, bounds.width - width)
            )
            let y = min(rect.maxY + 5, max(0, bounds.height - 24))
            labelView.frame = CGRect(x: x, y: y, width: width, height: 24)
        }
        outline.path = outlinePath.cgPath
    }

    private func ensureAnnotationViewCount(_ count: Int) {
        while labelViews.count < count {
            let labelView = UILabel()
            labelView.font = .boldSystemFont(ofSize: 12)
            labelView.textColor = .white
            labelView.textAlignment = .center
            labelView.layer.cornerRadius = 12
            labelView.clipsToBounds = true
            imageView.addSubview(labelView)
            labelViews.append(labelView)

            let changeButton = UIButton(type: .custom)
            changeButton.addTarget(
                self,
                action: #selector(changeCharacter),
                for: .touchUpInside
            )
            imageView.addSubview(changeButton)
            changeButtons.append(changeButton)
        }
    }

    @objc private func changeCharacter() {
        onChange?()
    }
}
