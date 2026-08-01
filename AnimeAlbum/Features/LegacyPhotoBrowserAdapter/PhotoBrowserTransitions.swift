@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

@MainActor
enum ReviewPhotoTransitionAnimation {
    static var duration: TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0 : 0.38
    }

    static func animator() -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(
            duration: duration,
            timingParameters: UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.2, y: 0),
                controlPoint2: CGPoint(x: 0, y: 1)
            )
        )
    }

    static func normalizedCropRect(_ rect: CGRect?) -> CGRect {
        guard let rect else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return rect.standardized.intersection(
            CGRect(x: 0, y: 0, width: 1, height: 1)
        )
    }

    static func zoomView(
        image: UIImage,
        frame: CGRect,
        cropRect: CGRect,
        cornerRadius: CGFloat
    ) -> UIImageView {
        let imageView = UIImageView(image: image)
        imageView.frame = frame
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerCurve = .continuous
        imageView.layer.cornerRadius = cornerRadius
        imageView.layer.contentsRect = cropRect
        return imageView
    }
}

@MainActor
final class ReviewPhotoPresentAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    func transitionDuration(
        using transitionContext: UIViewControllerContextTransitioning?
    ) -> TimeInterval {
        ReviewPhotoTransitionAnimation.duration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        guard let browser = transitionContext.viewController(forKey: .to)
                as? ReviewPhotoBrowserController,
              let destinationView = transitionContext.view(forKey: .to) else {
            transitionContext.completeTransition(false)
            return
        }

        container.addSubview(destinationView)
        destinationView.frame = transitionContext.finalFrame(for: browser)
        destinationView.layoutIfNeeded()
        browser.scrollToInitialIndexIfNeeded()
        browser.collectionView.layoutIfNeeded()

        guard !UIAccessibility.isReduceMotionEnabled else {
            fadeIn(destinationView, using: transitionContext)
            return
        }

        guard let thumbnail = browser.delegate?.photoBrowser(
            browser,
            thumbnailViewAt: browser.pageIndex
        ),
        let targetImageView = browser.visibleCell()?.transitionImageView,
        let image = targetImageView.image,
        !targetImageView.bounds.isEmpty else {
            fadeIn(destinationView, using: transitionContext)
            return
        }

        let startFrame = thumbnail.convert(thumbnail.bounds, to: container)
        let endFrame = targetImageView.convert(targetImageView.bounds, to: container)
        let startCrop = ReviewPhotoTransitionAnimation.normalizedCropRect(
            browser.transitionCropRect?(browser.pageIndex)
        )
        let zoomView = ReviewPhotoTransitionAnimation.zoomView(
            image: image,
            frame: startFrame,
            cropRect: startCrop,
            cornerRadius: thumbnail.layer.cornerRadius
        )

        browser.delegate?.photoBrowser(
            browser,
            setThumbnailHidden: true,
            at: browser.pageIndex
        )
        targetImageView.isHidden = true
        destinationView.backgroundColor = .clear
        container.addSubview(zoomView)

        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations {
            zoomView.frame = endFrame
            zoomView.layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            zoomView.layer.cornerRadius = 0
            destinationView.backgroundColor = .systemBackground
        }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            targetImageView.isHidden = false
            zoomView.removeFromSuperview()
            if !completed {
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: false,
                    at: browser.pageIndex
                )
                destinationView.removeFromSuperview()
            }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }

    private func fadeIn(
        _ destinationView: UIView,
        using transitionContext: UIViewControllerContextTransitioning
    ) {
        destinationView.alpha = 0
        destinationView.backgroundColor = .systemBackground
        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations { destinationView.alpha = 1 }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            if !completed { destinationView.removeFromSuperview() }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }
}

@MainActor
final class ReviewPhotoDismissAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    func transitionDuration(
        using transitionContext: UIViewControllerContextTransitioning?
    ) -> TimeInterval {
        ReviewPhotoTransitionAnimation.duration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        guard let browser = transitionContext.viewController(forKey: .from)
                as? ReviewPhotoBrowserController,
              let sourceView = transitionContext.view(forKey: .from) else {
            transitionContext.completeTransition(false)
            return
        }

        if let destinationView = transitionContext.view(forKey: .to) {
            container.insertSubview(destinationView, belowSubview: sourceView)
            destinationView.alpha = 1
            destinationView.layoutIfNeeded()
        }

        guard !UIAccessibility.isReduceMotionEnabled else {
            fadeOut(sourceView, browser: browser, using: transitionContext)
            return
        }

        guard let sourceImageView = browser.visibleCell()?.transitionImageView,
              let image = sourceImageView.image,
              !sourceImageView.bounds.isEmpty,
              let thumbnail = browser.delegate?.photoBrowser(
                browser,
                thumbnailViewAt: browser.pageIndex
              ) else {
            fadeOut(sourceView, browser: browser, using: transitionContext)
            return
        }

        let startFrame = sourceImageView.convert(sourceImageView.bounds, to: container)
        let endFrame = thumbnail.convert(thumbnail.bounds, to: container)
        let endCrop = ReviewPhotoTransitionAnimation.normalizedCropRect(
            browser.transitionCropRect?(browser.pageIndex)
        )
        let zoomView = ReviewPhotoTransitionAnimation.zoomView(
            image: image,
            frame: startFrame,
            cropRect: CGRect(x: 0, y: 0, width: 1, height: 1),
            cornerRadius: 0
        )

        sourceImageView.isHidden = true
        browser.delegate?.photoBrowser(
            browser,
            setThumbnailHidden: true,
            at: browser.pageIndex
        )
        container.addSubview(zoomView)

        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations {
            zoomView.frame = endFrame
            zoomView.layer.contentsRect = endCrop
            zoomView.layer.cornerRadius = thumbnail.layer.cornerRadius
            sourceView.backgroundColor = .clear
        }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            zoomView.removeFromSuperview()
            sourceImageView.isHidden = false
            if completed {
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: false,
                    at: browser.pageIndex
                )
                sourceView.removeFromSuperview()
                sourceView.backgroundColor = .systemBackground
            } else {
                sourceView.backgroundColor = .systemBackground
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: true,
                    at: browser.pageIndex
                )
            }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }

    private func fadeOut(
        _ sourceView: UIView,
        browser: ReviewPhotoBrowserController,
        using transitionContext: UIViewControllerContextTransitioning
    ) {
        let animator = ReviewPhotoTransitionAnimation.animator()
        animator.addAnimations { sourceView.alpha = 0 }
        animator.addCompletion { position in
            let completed = position == .end && !transitionContext.transitionWasCancelled
            sourceView.alpha = 1
            if completed {
                browser.delegate?.photoBrowser(
                    browser,
                    setThumbnailHidden: false,
                    at: browser.pageIndex
                )
                sourceView.removeFromSuperview()
            }
            transitionContext.completeTransition(completed)
        }
        animator.startAnimation()
    }
}
