@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

enum CharacterAnnotationStyle {
    static let cornerRadius: CGFloat = 4
    static let lineWidth: CGFloat = 3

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
final class ReviewPhotoBrowserCell: JXZoomImageCell {
    static let reviewReuseIdentifier = "ReviewPhotoBrowserCell"
    var loadTask: Task<Void, Never>?

    private let registeredOutline = CAShapeLayer()
    private let unregisteredOutline = CAShapeLayer()
    private var labelViews: [UILabel] = []
    private var changeButtons: [UIButton] = []
    private var heads: [HeadDetection] = []
    private var onChange: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.isUserInteractionEnabled = true
        singleTapGesture.isEnabled = false
        configureOutlineLayer(
            registeredOutline,
            color: CharacterAnnotationStyle.uiColor(isRegistered: true)
        )
        configureOutlineLayer(
            unregisteredOutline,
            color: CharacterAnnotationStyle.uiColor(isRegistered: false)
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        loadTask?.cancel()
        loadTask = nil
        heads = []
        onChange = nil
        registeredOutline.path = nil
        unregisteredOutline.path = nil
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
            changeButtons[index].isHidden = !isVisible
            guard isVisible else {
                labelViews[index].isHidden = true
                continue
            }
            let isRegistered = heads[index].characterID != nil
            labelViews[index].isHidden = !isRegistered
            labelViews[index].text = label
            labelViews[index].backgroundColor = CharacterAnnotationStyle.uiColor(
                isRegistered: isRegistered
            )
        }
        if heads.isEmpty {
            registeredOutline.path = nil
            unregisteredOutline.path = nil
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !heads.isEmpty else { return }
        let bounds = imageView.bounds
        let registeredPath = CGMutablePath()
        let unregisteredPath = CGMutablePath()
        for (index, head) in heads.enumerated() {
            let box = head.box
            let rect = CGRect(
                x: CGFloat(box.minX) * bounds.width,
                y: CGFloat(box.minY) * bounds.height,
                width: CGFloat(box.maxX - box.minX) * bounds.width,
                height: CGFloat(box.maxY - box.minY) * bounds.height
            ).intersection(bounds)
            let path = CharacterAnnotationStyle.cornerPath(in: rect)
            if head.characterID == nil {
                unregisteredPath.addPath(path)
            } else {
                registeredPath.addPath(path)
            }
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
        registeredOutline.path = registeredPath
        unregisteredOutline.path = unregisteredPath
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
        imageView.layer.addSublayer(layer)
    }

    private func ensureAnnotationViewCount(_ count: Int) {
        while labelViews.count < count {
            let labelView = UILabel()
            labelView.font = .boldSystemFont(ofSize: 12)
            labelView.textColor = .black
            labelView.textAlignment = .center
            labelView.layer.cornerRadius = CharacterAnnotationStyle.cornerRadius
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
