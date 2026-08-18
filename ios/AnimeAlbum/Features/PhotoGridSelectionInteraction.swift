import SwiftUI
import UIKit

struct PhotoGridSelectionLocation {
    let point: CGPoint
    let containerSize: CGSize
}

struct FixedColumnPhotoGridGeometry {
    let columnCount: Int
    let spacing: CGFloat

    var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: spacing),
            count: columnCount
        )
    }

    func itemLength(containerWidth: CGFloat) -> CGFloat {
        let totalSpacing = spacing * CGFloat(max(columnCount - 1, 0))
        return max(
            (containerWidth - totalSpacing) / CGFloat(max(columnCount, 1)),
            1
        )
    }

    func itemIndex(
        at location: PhotoGridSelectionLocation,
        itemCount: Int
    ) -> Int? {
        guard columnCount > 0,
              itemCount > 0,
              location.containerSize.width > 0 else {
            return nil
        }
        let itemLength = itemLength(
            containerWidth: location.containerSize.width
        )

        let point = location.point
        guard point.x >= 0, point.y >= 0 else { return nil }
        let stride = itemLength + spacing
        let column = Int(point.x / stride)
        let row = Int(point.y / stride)
        guard column >= 0, column < columnCount else { return nil }
        let positionInColumn = point.x - CGFloat(column) * stride
        let positionInRow = point.y - CGFloat(row) * stride
        guard positionInColumn <= itemLength,
              positionInRow <= itemLength else {
            return nil
        }
        let index = row * columnCount + column
        return index < itemCount ? index : nil
    }
}

private struct PhotoGridReorderingAnimationModifier<ItemID: Hashable>: ViewModifier {
    let itemIDs: [ItemID]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(
            reduceMotion ? nil : .snappy,
            value: itemIDs
        )
    }
}

extension View {
    /// Shared photo-grid reordering policy for character albums and unresolved
    /// clusters. `.snappy` runs when `itemIDs` change; Reduce Motion uses `nil`.
    func photoGridReorderingAnimation<ItemID: Hashable>(
        itemIDs: [ItemID]
    ) -> some View {
        modifier(PhotoGridReorderingAnimationModifier(itemIDs: itemIDs))
    }
}

struct PhotoGridDragSelectionState<ID: Hashable> {
    let anchorIndex: Int
    let initialSelection: Set<ID>
    let shouldSelect: Bool
    var currentIndex: Int?

    static func update(
        existing state: Self?,
        currentIndex: Int,
        itemIDs: [ID],
        selection: Set<ID>
    ) -> (state: Self, selection: Set<ID>)? {
        guard itemIDs.indices.contains(currentIndex) else { return nil }
        let state = state ?? Self(
            anchorIndex: currentIndex,
            initialSelection: selection,
            shouldSelect: !selection.contains(itemIDs[currentIndex])
        )
        guard itemIDs.indices.contains(state.anchorIndex),
              state.currentIndex != currentIndex else {
            return nil
        }

        let lowerBound = min(state.anchorIndex, currentIndex)
        let upperBound = max(state.anchorIndex, currentIndex)
        let activeRange = Set(itemIDs[lowerBound...upperBound])
        var nextSelection = state.initialSelection
        if state.shouldSelect {
            nextSelection.formUnion(activeRange)
        } else {
            nextSelection.subtract(activeRange)
        }

        var nextState = state
        nextState.currentIndex = currentIndex
        return (nextState, nextSelection)
    }
}

struct HorizontalPhotoSelectionInteraction: UIViewRepresentable {
    let isEnabled: Bool
    let canBegin: (PhotoGridSelectionLocation) -> Bool
    let onBegan: (PhotoGridSelectionLocation) -> Void
    let onChanged: (PhotoGridSelectionLocation) -> Void
    let onEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.isUserInteractionEnabled = false
        view.onDidMoveToWindow = { [weak coordinator = context.coordinator] view in
            coordinator?.attach(toEnclosingScrollViewFrom: view)
        }
        return view
    }

    func updateUIView(_ view: AttachmentView, context: Context) {
        context.coordinator.update(parent: self)
        context.coordinator.attach(toEnclosingScrollViewFrom: view)
    }

    static func dismantleUIView(_ view: AttachmentView, coordinator: Coordinator) {
        view.onDidMoveToWindow = nil
        coordinator.detach()
    }

    final class AttachmentView: UIView {
        var onDidMoveToWindow: ((UIView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onDidMoveToWindow?(self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private static let autoScrollEdgeHeight: CGFloat = 72
        private static let minimumAutoScrollSpeed: CGFloat = 48
        private static let maximumAutoScrollSpeed: CGFloat = 360

        private var parent: HorizontalPhotoSelectionInteraction
        private weak var scrollView: UIScrollView?
        private weak var attachmentView: AttachmentView?
        private var displayLink: CADisplayLink?
        private var lastWindowLocation: CGPoint?
        private lazy var selectionPan: UIPanGestureRecognizer = {
            let gesture = UIPanGestureRecognizer(
                target: self,
                action: #selector(handleSelectionPan(_:))
            )
            gesture.delegate = self
            gesture.maximumNumberOfTouches = 1
            gesture.cancelsTouchesInView = true
            return gesture
        }()

        init(parent: HorizontalPhotoSelectionInteraction) {
            self.parent = parent
        }

        func update(parent: HorizontalPhotoSelectionInteraction) {
            self.parent = parent
            if selectionPan.isEnabled != parent.isEnabled {
                selectionPan.isEnabled = parent.isEnabled
            }
            if !parent.isEnabled {
                stopAutoScroll()
            }
        }

        func attach(toEnclosingScrollViewFrom view: UIView) {
            guard view.window != nil else { return }

            var ancestor = view.superview
            while let current = ancestor, !(current is UIScrollView) {
                ancestor = current.superview
            }
            guard let scrollView = ancestor as? UIScrollView else { return }
            if self.scrollView === scrollView {
                attachmentView = view as? AttachmentView
                return
            }

            detach()
            self.scrollView = scrollView
            attachmentView = view as? AttachmentView
            scrollView.addGestureRecognizer(selectionPan)
            scrollView.panGestureRecognizer.require(toFail: selectionPan)
            selectionPan.isEnabled = parent.isEnabled
        }

        func detach() {
            stopAutoScroll()
            selectionPan.view?.removeGestureRecognizer(selectionPan)
            scrollView = nil
            attachmentView = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled,
                  gestureRecognizer === selectionPan,
                  let scrollView,
                  let window = scrollView.window,
                  let location = selectionLocation(
                    fromWindowPoint: selectionPan.location(in: window)
                  ) else {
                return false
            }

            let velocity = selectionPan.velocity(in: scrollView)
            return abs(velocity.x) > abs(velocity.y)
                && parent.canBegin(location)
        }

        @objc private func handleSelectionPan(_ gesture: UIPanGestureRecognizer) {
            guard let window = gesture.view?.window else { return }
            let location = gesture.location(in: window)

            switch gesture.state {
            case .began:
                lastWindowLocation = location
                if let selectionLocation = selectionLocation(
                    fromWindowPoint: location
                ) {
                    parent.onBegan(selectionLocation)
                }
                startAutoScroll()

            case .changed:
                lastWindowLocation = location
                if let selectionLocation = selectionLocation(
                    fromWindowPoint: location
                ) {
                    parent.onChanged(selectionLocation)
                }

            case .ended, .cancelled, .failed:
                stopAutoScroll()
                parent.onEnded()

            default:
                break
            }
        }

        private func startAutoScroll() {
            guard displayLink == nil else { return }
            let displayLink = CADisplayLink(
                target: self,
                selector: #selector(handleAutoScrollFrame(_:))
            )
            displayLink.add(to: .main, forMode: .common)
            self.displayLink = displayLink
        }

        private func stopAutoScroll() {
            displayLink?.invalidate()
            displayLink = nil
            lastWindowLocation = nil
        }

        @objc private func handleAutoScrollFrame(_ displayLink: CADisplayLink) {
            guard parent.isEnabled,
                  let scrollView,
                  let window = scrollView.window,
                  let location = lastWindowLocation else { return }

            let visibleFrame = scrollView.convert(scrollView.bounds, to: window)
            let topDepth = max(
                0,
                visibleFrame.minY + Self.autoScrollEdgeHeight - location.y
            )
            let bottomDepth = max(
                0,
                location.y - (visibleFrame.maxY - Self.autoScrollEdgeHeight)
            )
            guard topDepth > 0 || bottomDepth > 0 else { return }

            let direction: CGFloat = bottomDepth > topDepth ? 1 : -1
            let depth = min(max(topDepth, bottomDepth), Self.autoScrollEdgeHeight)
            let progress = depth / Self.autoScrollEdgeHeight
            let speed = Self.minimumAutoScrollSpeed
                + (Self.maximumAutoScrollSpeed - Self.minimumAutoScrollSpeed) * progress
            let duration = max(displayLink.targetTimestamp - displayLink.timestamp, 1 / 120)
            let proposedOffset = scrollView.contentOffset.y + direction * speed * duration
            let minimumOffset = -scrollView.adjustedContentInset.top
            let maximumOffset = max(
                minimumOffset,
                scrollView.contentSize.height
                    - scrollView.bounds.height
                    + scrollView.adjustedContentInset.bottom
            )
            let clampedOffset = min(max(proposedOffset, minimumOffset), maximumOffset)
            guard clampedOffset != scrollView.contentOffset.y else { return }

            scrollView.setContentOffset(
                CGPoint(x: scrollView.contentOffset.x, y: clampedOffset),
                animated: false
            )
            DispatchQueue.main.async { [weak self] in
                guard let self, let location = self.lastWindowLocation else { return }
                guard let selectionLocation = self.selectionLocation(
                    fromWindowPoint: location
                ) else {
                    return
                }
                self.parent.onChanged(selectionLocation)
            }
        }

        private func selectionLocation(
            fromWindowPoint point: CGPoint
        ) -> PhotoGridSelectionLocation? {
            guard let attachmentView, let window = attachmentView.window else {
                return nil
            }
            return PhotoGridSelectionLocation(
                point: attachmentView.convert(point, from: window),
                containerSize: attachmentView.bounds.size
            )
        }
    }
}
