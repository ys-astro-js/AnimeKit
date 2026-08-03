import UIKit

@MainActor
final class ReviewPhotoBrowserTitleView: UIView {
    private let materialBackground = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemThinMaterial)
    )
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let labels = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureLabels()
        configureHierarchy()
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
        updateForegroundStyle(foregroundStyle)
        accessibilityLabel = "\(name), \(position)"
        invalidateIntrinsicContentSize()
    }

    func updateForegroundStyle(
        _ foregroundStyle: PhotoBrowserTitleContrastPolicy.ForegroundStyle
    ) {
        titleLabel.textColor = foregroundStyle.titleColor
        subtitleLabel.textColor = foregroundStyle.subtitleColor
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

    private func configureLabels() {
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
    }

    private func configureHierarchy() {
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
    }
}
