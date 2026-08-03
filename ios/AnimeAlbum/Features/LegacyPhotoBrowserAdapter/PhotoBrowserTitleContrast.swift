@preconcurrency import JXPhotoBrowser
import CoreImage
import UIKit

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
final class ReviewPhotoBrowserTitleContrastController {
    private enum Metrics {
        static let updateDelay: TimeInterval = 0.12
        static let transitionDuration: TimeInterval = 0.2
    }

    let titleView = ReviewPhotoBrowserTitleView()

    private weak var browser: JXPhotoBrowserViewController?
    private weak var navigationBar: UINavigationBar?
    private var policy = PhotoBrowserTitleContrastPolicy()
    private var displayedStyle:
        PhotoBrowserTitleContrastPolicy.ForegroundStyle = .dark
    private var pendingUpdate: DispatchWorkItem?
    private var lastLayoutSize = CGSize.zero

    func connect(
        browser: JXPhotoBrowserViewController,
        navigationBar: UINavigationBar
    ) {
        self.browser = browser
        self.navigationBar = navigationBar
        displayedStyle = defaultForegroundStyle(
            for: browser.traitCollection
        )
    }

    func updateTitle(name: String, position: String) {
        titleView.update(
            name: name,
            position: position,
            foregroundStyle: displayedStyle
        )
        navigationBar?.setNeedsLayout()
    }

    func resetForContentChange() {
        policy.reset()
    }

    func traitCollectionDidChange() {
        policy.reset()
        scheduleUpdate()
    }

    func layoutDidChange(to size: CGSize) {
        guard size != lastLayoutSize else { return }
        lastLayoutSize = size
        scheduleUpdate()
    }

    func scheduleUpdate() {
        pendingUpdate?.cancel()
        let update = DispatchWorkItem { [weak self] in
            self?.updateContrast()
        }
        pendingUpdate = update
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Metrics.updateDelay,
            execute: update
        )
    }

    private func updateContrast() {
        guard #available(iOS 26.0, *),
              let browser,
              let navigationBar,
              let cell = browser.visibleZoomImageCell(),
              let image = cell.imageView.image else {
            applyDefaultForegroundStyle()
            return
        }
        browser.view.layoutIfNeeded()
        navigationBar.layoutIfNeeded()

        guard let titleRect = titleView.textRect(in: navigationBar) else {
            applyDefaultForegroundStyle()
            return
        }
        let titleRectInImageView = navigationBar.convert(
            titleRect,
            to: cell.imageView
        )
        let visibleImageRect = titleRectInImageView.intersection(
            cell.imageView.bounds
        )
        let titleArea = titleRectInImageView.width
            * titleRectInImageView.height
        guard titleArea > 0, !visibleImageRect.isNull else {
            applyDefaultForegroundStyle()
            return
        }

        let imageCoverage = visibleImageRect.width
            * visibleImageRect.height
            / titleArea
        guard let imageLuminance = PhotoBrowserImageLuminanceSampler.average(
            of: image,
            imageViewBounds: cell.imageView.bounds,
            visibleRect: visibleImageRect
        ) else {
            applyDefaultForegroundStyle()
            return
        }
        let backgroundColor = UIColor.systemBackground.resolvedColor(
            with: browser.traitCollection
        )
        let backgroundLuminance = PhotoBrowserImageLuminanceSampler.relative(
            color: backgroundColor
        )
        let luminance = imageLuminance * imageCoverage
            + backgroundLuminance * (1 - imageCoverage)
        applyForegroundStyle(
            policy.foregroundStyle(for: luminance),
            animated: true
        )
    }

    private func applyDefaultForegroundStyle() {
        policy.reset()
        guard let browser else { return }
        applyForegroundStyle(
            defaultForegroundStyle(for: browser.traitCollection),
            animated: true
        )
    }

    private func defaultForegroundStyle(
        for traitCollection: UITraitCollection
    ) -> PhotoBrowserTitleContrastPolicy.ForegroundStyle {
        traitCollection.userInterfaceStyle == .dark ? .light : .dark
    }

    private func applyForegroundStyle(
        _ style: PhotoBrowserTitleContrastPolicy.ForegroundStyle,
        animated: Bool
    ) {
        guard displayedStyle != style else { return }
        displayedStyle = style
        let changes = {
            self.titleView.updateForegroundStyle(style)
        }
        guard animated,
              titleView.window != nil,
              !UIAccessibility.isReduceMotionEnabled else {
            changes()
            return
        }
        UIView.transition(
            with: titleView,
            duration: Metrics.transitionDuration,
            options: [
                .transitionCrossDissolve,
                .beginFromCurrentState,
                .allowAnimatedContent,
            ],
            animations: changes
        )
    }
}

@MainActor
private enum PhotoBrowserImageLuminanceSampler {
    private static let context = CIContext(options: [
        .cacheIntermediates: false,
    ])
    private static let sRGBColorSpace = CGColorSpace(
        name: CGColorSpace.sRGB
    )!

    static func average(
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
        context.render(
            outputImage,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: sRGBColorSpace
        )
        return relative(
            red: CGFloat(pixel[0]) / 255,
            green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255
        )
    }

    static func relative(color: UIColor) -> CGFloat {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: nil) else {
            return 0
        }
        return relative(red: red, green: green, blue: blue)
    }

    private static func relative(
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
}
