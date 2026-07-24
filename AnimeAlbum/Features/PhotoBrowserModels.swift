@preconcurrency import JXPhotoBrowser
import SwiftUI
import UIKit

struct PhotoBrowserItem: Identifiable {
    let id: UUID
    let assetIdentifier: String
    let title: String
    let subtitle: String?
    let actionIDs: Set<UUID>
    let annotationHeads: [HeadDetection]
    let transitionCropRect: CGRect?

    init(
        id: UUID,
        assetIdentifier: String,
        title: String,
        subtitle: String? = nil,
        actionIDs: Set<UUID>,
        annotationHeads: [HeadDetection],
        transitionCropRect: CGRect?
    ) {
        self.id = id
        self.assetIdentifier = assetIdentifier
        self.title = title
        self.subtitle = subtitle
        self.actionIDs = actionIDs
        self.annotationHeads = annotationHeads
        self.transitionCropRect = transitionCropRect
    }
}

struct PhotoBrowserActionConfiguration {
    enum Behavior {
        case immediate
        case destructiveConfirmation(message: String, actionTitle: String)
    }

    let title: String
    let systemImage: String?
    let behavior: Behavior

    static let characterAssignment = PhotoBrowserActionConfiguration(
        title: "캐릭터 변경",
        systemImage: "person.crop.circle",
        behavior: .immediate
    )

    static let duplicateMerge = PhotoBrowserActionConfiguration(
        title: "병합",
        systemImage: nil,
        behavior: .destructiveConfirmation(
                message: "현재 이미지만 유지하고 나머지 이미지는 삭제됩니다.",
            actionTitle: "병합"
        )
    )
}

@MainActor
enum DestructiveActionSheetFactory {
    static func make(
        message: String,
        actionTitle: String,
        onConfirm: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void = {}
    ) -> UIAlertController {
        let controller = UIAlertController(
            title: nil,
            message: message,
            preferredStyle: .actionSheet
        )
        controller.addAction(
            UIAlertAction(title: actionTitle, style: .destructive) { _ in
                onConfirm()
            }
        )
        controller.addAction(
            UIAlertAction(title: "취소", style: .cancel) { _ in
                onCancel()
            }
        )
        return controller
    }
}

struct PhotoBrowserRequest: Identifiable {
    let id = UUID()
    let items: [PhotoBrowserItem]
    let initialItemID: UUID
    let initialImage: UIImage?
    let actionConfiguration: PhotoBrowserActionConfiguration

    init(
        items: [PhotoBrowserItem],
        initialItemID: UUID,
        initialImage: UIImage? = nil,
        actionConfiguration: PhotoBrowserActionConfiguration = .characterAssignment
    ) {
        self.items = items
        self.initialItemID = initialItemID
        self.initialImage = initialImage
        self.actionConfiguration = actionConfiguration
    }

    init(
        heads: [HeadDetection],
        initialHeadID: UUID,
        initialImage: UIImage? = nil,
        title: (HeadDetection) -> String,
        actionIDs: (HeadDetection) -> Set<UUID> = { [$0.id] },
        transitionCropRect: (HeadDetection) -> CGRect? = { _ in nil },
        actionConfiguration: PhotoBrowserActionConfiguration = .characterAssignment
    ) {
        items = heads.map { head in
            PhotoBrowserItem(
                id: head.id,
                assetIdentifier: head.assetIdentifier,
                title: title(head),
                actionIDs: actionIDs(head),
                annotationHeads: [head],
                transitionCropRect: transitionCropRect(head)
            )
        }
        initialItemID = initialHeadID
        self.initialImage = initialImage
        self.actionConfiguration = actionConfiguration
    }
}

@MainActor
final class WeakSourceView {
    weak var view: UIView?

    init(_ view: UIView) {
        self.view = view
    }
}

@MainActor
final class PhotoBrowserSourceRegistry {
    static let shared = PhotoBrowserSourceRegistry()
    private var sources: [UUID: WeakSourceView] = [:]

    func register(_ view: UIView, for id: UUID) {
        sources = sources.filter { $0.value.view != nil }
        sources[id] = WeakSourceView(view)
    }

    func unregister(_ view: UIView, for id: UUID) {
        guard sources[id]?.view === view else { return }
        sources.removeValue(forKey: id)
    }

    func source(for id: UUID) -> UIView? {
        guard let view = sources[id]?.view, view.window != nil else { return nil }
        return view
    }
}

@MainActor
final class PhotoBrowserSourceImageView: UIImageView {
    var sourceID: UUID?
    override var intrinsicContentSize: CGSize { .zero }
}

@MainActor
struct PhotoBrowserThumbnailSource: UIViewRepresentable {
    let id: UUID
    let image: UIImage?
    let cornerRadius: CGFloat

    func makeUIView(context: Context) -> UIImageView {
        let imageView = PhotoBrowserSourceImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isUserInteractionEnabled = false
        imageView.layer.cornerCurve = .continuous
        imageView.sourceID = id
        PhotoBrowserSourceRegistry.shared.register(imageView, for: id)
        return imageView
    }

    func updateUIView(_ imageView: UIImageView, context: Context) {
        if let sourceView = imageView as? PhotoBrowserSourceImageView,
           let previousID = sourceView.sourceID,
           previousID != id {
            PhotoBrowserSourceRegistry.shared.unregister(sourceView, for: previousID)
            sourceView.sourceID = id
        }
        imageView.image = image
        imageView.layer.cornerRadius = cornerRadius
        PhotoBrowserSourceRegistry.shared.register(imageView, for: id)
    }

    static func dismantleUIView(_ imageView: UIImageView, coordinator: ()) {
        guard let sourceView = imageView as? PhotoBrowserSourceImageView,
              let id = sourceView.sourceID else { return }
        PhotoBrowserSourceRegistry.shared.unregister(sourceView, for: id)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: UIImageView,
        context: Context
    ) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else {
            return .zero
        }
        return CGSize(width: width, height: height)
    }
}
