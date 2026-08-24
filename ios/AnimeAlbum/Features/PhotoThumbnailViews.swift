import OSLog
import SwiftUI
import UIKit

struct LoadingSkeleton: View {
    var cornerRadius: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(uiColor: .tertiarySystemFill))
            .phaseAnimator(reduceMotion ? [false] : [false, true]) {
                content,
                isDimmed in
                content.opacity(isDimmed ? 0.55 : 1)
            } animation: { _ in
                .easeInOut(duration: 0.9)
            }
            .accessibilityHidden(true)
    }
}

struct PhotoThumbnailRequest: Hashable, Sendable {
    let assetIdentifier: String
    let pixelWidth: Int
    let pixelHeight: Int

    init?(
        assetIdentifier: String,
        viewSize: CGSize,
        displayScale: CGFloat
    ) {
        guard viewSize.width.isFinite,
              viewSize.height.isFinite,
              displayScale.isFinite,
              viewSize.width > 0,
              viewSize.height > 0,
              displayScale > 0 else {
            return nil
        }
        self.assetIdentifier = assetIdentifier
        pixelWidth = Int((viewSize.width * displayScale).rounded(.up))
        pixelHeight = Int((viewSize.height * displayScale).rounded(.up))
    }

    var size: CGSize {
        CGSize(width: pixelWidth, height: pixelHeight)
    }

    var cacheRequest: PhotoThumbnailCacheRequest {
        PhotoThumbnailCacheRequest(
            assetIdentifier: assetIdentifier,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
    }

    func sourceSize(for crop: NormalizedBox) -> CGSize {
        let cropWidth = CGFloat(crop.maxX - crop.minX)
        let cropHeight = CGFloat(crop.maxY - crop.minY)
        guard cropWidth > 0, cropHeight > 0 else { return size }
        return CGSize(
            width: Self.roundedCacheDimension(
                CGFloat(pixelWidth) / cropWidth
            ),
            height: Self.roundedCacheDimension(
                CGFloat(pixelHeight) / cropHeight
            )
        )
    }

    func cacheRequest(for crop: NormalizedBox) -> PhotoThumbnailCacheRequest {
        let size = sourceSize(for: crop)
        return PhotoThumbnailCacheRequest(
            assetIdentifier: assetIdentifier,
            pixelWidth: Int(size.width),
            pixelHeight: Int(size.height)
        )
    }

    func cacheKey(for id: UUID, crop: NormalizedBox) -> NSString {
        let cropKey = "\(crop.minX),\(crop.minY),\(crop.maxX),\(crop.maxY)"
        return "\(id.uuidString):\(cropKey):\(pixelWidth)x\(pixelHeight)" as NSString
    }

    private static func roundedCacheDimension(_ value: CGFloat) -> CGFloat {
        let increment: CGFloat = 64
        return (value / increment).rounded(.up) * increment
    }
}

struct PhotoThumbnailPreheatTarget<ID: Hashable & Sendable>: Equatable {
    let id: ID
    let request: PhotoThumbnailCacheRequest

    static func sized(
        id: ID,
        assetIdentifier: String,
        crop: NormalizedBox? = nil,
        viewSize: CGSize,
        displayScale: CGFloat
    ) -> Self? {
        guard let request = PhotoThumbnailRequest(
            assetIdentifier: assetIdentifier,
            viewSize: viewSize,
            displayScale: displayScale
        ) else {
            return nil
        }
        let cacheRequest = crop.map(request.cacheRequest(for:))
            ?? request.cacheRequest
        return Self(id: id, request: cacheRequest)
    }

    static func square(
        id: ID,
        assetIdentifier: String,
        crop: NormalizedBox? = nil,
        geometry: FixedColumnPhotoGridGeometry,
        containerWidth: CGFloat,
        displayScale: CGFloat
    ) -> Self? {
        let itemLength = geometry.itemLength(
            containerWidth: containerWidth
        )
        return sized(
            id: id,
            assetIdentifier: assetIdentifier,
            crop: crop,
            viewSize: CGSize(width: itemLength, height: itemLength),
            displayScale: displayScale
        )
    }
}

@MainActor
private final class PhotoThumbnailPreheatCoordinator {
    private var activeRequests = Set<PhotoThumbnailCacheRequest>()
    private var lastVisibleIDs: [AnyHashable] = []

    func updateVisibleIDs<ID: Hashable & Sendable>(
        _ visibleIDs: [ID],
        targets: [PhotoThumbnailPreheatTarget<ID>],
        photos: any PhotoThumbnailProviding
    ) {
        lastVisibleIDs = visibleIDs.map(AnyHashable.init)
        apply(targets: targets, photos: photos)
    }

    func updateTargets<ID: Hashable & Sendable>(
        _ targets: [PhotoThumbnailPreheatTarget<ID>],
        photos: any PhotoThumbnailProviding
    ) {
        apply(targets: targets, photos: photos)
    }

    func stop(photos: any PhotoThumbnailProviding) {
        guard !activeRequests.isEmpty else { return }
        let requests = activeRequests
        activeRequests.removeAll()
        Task {
            await photos.stopCachingThumbnails(Array(requests))
        }
    }

    private func apply<ID: Hashable & Sendable>(
        targets: [PhotoThumbnailPreheatTarget<ID>],
        photos: any PhotoThumbnailProviding
    ) {
        let visibleIDs = lastVisibleIDs.compactMap { $0.base as? ID }
        guard !visibleIDs.isEmpty, !targets.isEmpty else {
            stop(photos: photos)
            return
        }
        let indicesByID = Dictionary(
            uniqueKeysWithValues: targets.enumerated().map {
                ($0.element.id, $0.offset)
            }
        )
        let visibleIndices = visibleIDs.compactMap { indicesByID[$0] }
        guard let first = visibleIndices.min(),
              let last = visibleIndices.max() else {
            stop(photos: photos)
            return
        }

        let padding = max(12, visibleIndices.count * 2)
        let lowerBound = max(0, first - padding)
        let upperBound = min(targets.count - 1, last + padding)
        let nextRequests = Set(
            targets[lowerBound...upperBound].map(\.request)
        )
        let removed = activeRequests.subtracting(nextRequests)
        let added = nextRequests.subtracting(activeRequests)
        guard !removed.isEmpty || !added.isEmpty else { return }
        activeRequests = nextRequests

        Task {
            if !removed.isEmpty {
                await photos.stopCachingThumbnails(Array(removed))
            }
            if !added.isEmpty {
                await photos.startCachingThumbnails(Array(added))
            }
        }
    }
}

private struct PhotoThumbnailPreheatingModifier<
    ID: Hashable & Sendable
>: ViewModifier {
    let targets: [PhotoThumbnailPreheatTarget<ID>]
    let photos: any PhotoThumbnailProviding
    @State private var coordinator = PhotoThumbnailPreheatCoordinator()

    func body(content: Content) -> some View {
        content
            .onScrollTargetVisibilityChange(idType: ID.self) { visibleIDs in
                coordinator.updateVisibleIDs(
                    visibleIDs,
                    targets: targets,
                    photos: photos
                )
            }
            .onChange(of: targets) { _, newTargets in
                coordinator.updateTargets(newTargets, photos: photos)
            }
            .onDisappear {
                coordinator.stop(photos: photos)
            }
    }
}

extension View {
    func preheatPhotoThumbnails<ID: Hashable & Sendable>(
        targets: [PhotoThumbnailPreheatTarget<ID>],
        photos: any PhotoThumbnailProviding
    ) -> some View {
        modifier(
            PhotoThumbnailPreheatingModifier(
                targets: targets,
                photos: photos
            )
        )
    }
}

struct PhotoThumbnailView: View {
    let photos: any PhotoThumbnailProviding
    let assetIdentifier: String
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @State private var image: UIImage?
    @State private var isLoading = true

    var body: some View {
        Group {
            if assetIdentifier.isEmpty {
                CharacterImagePlaceholder()
            } else {
                GeometryReader { proxy in
                    let request = PhotoThumbnailRequest(
                        assetIdentifier: assetIdentifier,
                        viewSize: proxy.size,
                        displayScale: displayScale
                    )
                    ZStack {
                        Rectangle().fill(.quaternary)
                        if let image {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else if isLoading {
                            LoadingSkeleton()
                        } else {
                            Image(systemName: "photo")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .task(
                        id: PhotoImageLoadTaskID(
                            request: request,
                            scenePhase: scenePhase
                        )
                    ) {
                        guard scenePhase == .active else { return }
                        guard let request else {
                            image = nil
                            isLoading = false
                            return
                        }
                        if image == nil {
                            isLoading = true
                        }
                        for await update in photos.thumbnailUpdates(
                            for: request.assetIdentifier,
                            size: request.size
                        ) {
                            guard !Task.isCancelled else { return }
                            image = update.image
                            if update.isFinal {
                                isLoading = false
                            }
                        }
                        guard !Task.isCancelled else { return }
                        isLoading = false
                    }
                }
            }
        }
        .clipped()
    }
}

struct CharacterImagePlaceholder: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            Image(systemName: "person.crop.square")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
        }
    }
}

struct CroppedHeadThumbnailView: View {
    let photos: any PhotoThumbnailProviding
    let head: HeadDetection
    var onSourceImageLoaded: ((UIImage) -> Void)? = nil
    var onCroppedImageLoaded: ((UIImage) -> Void)? = nil
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var loadedContentID: CroppedHeadThumbnailContentID?
    private static let croppedImageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        cache.totalCostLimit = 128 * 1_024 * 1_024
        return cache
    }()
    nonisolated private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "AnimeKit",
        category: "PhotoThumbnail"
    )

    var body: some View {
        GeometryReader { proxy in
            let request = PhotoThumbnailRequest(
                assetIdentifier: head.assetIdentifier,
                viewSize: proxy.size,
                displayScale: displayScale
            )
            let contentID = CroppedHeadThumbnailContentID(
                request: request,
                headID: head.id,
                assetIdentifier: head.assetIdentifier,
                box: head.box
            )
            ZStack {
                Rectangle().fill(.quaternary)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if isLoading {
                    LoadingSkeleton()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .task(
                id: CroppedHeadImageLoadTaskID(
                    contentID: contentID,
                    scenePhase: scenePhase
                )
            ) {
                guard scenePhase == .active else { return }
                guard let request else {
                    image = nil
                    isLoading = false
                    return
                }
                if loadedContentID != contentID {
                    image = nil
                    isLoading = true
                    loadedContentID = contentID
                }
                await loadImage(request: request)
            }
        }
        .clipped()
        .accessibilityLabel("캐릭터 크롭")
    }

    @MainActor
    private func loadImage(request: PhotoThumbnailRequest) async {
        let cacheKey = request.cacheKey(for: head.id, crop: head.box)
        let hasCachedImage: Bool
        if let cached = Self.croppedImageCache.object(forKey: cacheKey) {
            image = cached
            onCroppedImageLoaded?(cached)
            isLoading = false
            hasCachedImage = true
            guard onSourceImageLoaded != nil else { return }
        } else {
            hasCachedImage = false
            if image == nil {
                isLoading = true
            }
        }

        var finalSource: UIImage?
        for await update in photos.thumbnailUpdates(
            for: request.assetIdentifier,
            size: request.sourceSize(for: head.box)
        ) {
            guard !Task.isCancelled else { return }
            onSourceImageLoaded?(update.image)
            if update.isFinal {
                finalSource = update.image
                break
            }
            guard !hasCachedImage,
                  let preview = await croppedImage(from: update.image) else {
                continue
            }
            image = preview
            onCroppedImageLoaded?(preview)
        }
        guard !Task.isCancelled else { return }
        guard let finalSource else {
            isLoading = false
            return
        }
        if hasCachedImage { return }
        let croppedImage = await croppedImage(from: finalSource)
        guard !Task.isCancelled else { return }
        if let croppedImage {
            image = croppedImage
            let cost = croppedImage.cgImage.map {
                $0.bytesPerRow * $0.height
            } ?? 0
            Self.croppedImageCache.setObject(
                croppedImage,
                forKey: cacheKey,
                cost: cost
            )
            onCroppedImageLoaded?(croppedImage)
        }
        isLoading = false
    }

    private func croppedImage(from source: UIImage) async -> UIImage? {
        let box = head.box
        return await Task.detached(priority: .userInitiated) {
            autoreleasepool {
                do {
                    return try ImageTensorFactory.croppedImage(
                        image: source,
                        normalizedBox: box
                    )
                } catch {
                    Self.logger.error(
                        "캐릭터 썸네일 크롭에 실패했습니다. error=\(error.localizedDescription, privacy: .public)"
                    )
                    return nil
                }
            }
        }.value
    }
}

struct DetectedHeadThumbnailView: View {
    let photos: any PhotoThumbnailProviding
    let head: HeadDetection
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @State private var image: UIImage?
    @State private var isLoading = true

    var body: some View {
        GeometryReader { proxy in
            let request = PhotoThumbnailRequest(
                assetIdentifier: head.assetIdentifier,
                viewSize: proxy.size,
                displayScale: displayScale
            )
            ZStack {
                Rectangle().fill(.black)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                    let boxRect = ImageGeometry.displayedRect(
                        for: head.box,
                        imageSize: image.size,
                        containerSize: proxy.size
                    )
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: proxy.size))
                        path.addRect(boxRect)
                    }
                    .fill(.black.opacity(0.48), style: FillStyle(eoFill: true))
                    RoundedBoundingBoxCorners()
                        .stroke(
                            CharacterAnnotationStyle.color(
                                isRegistered: head.characterID != nil
                            ),
                            style: StrokeStyle(
                                lineWidth: CharacterAnnotationStyle.lineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .frame(width: boxRect.width, height: boxRect.height)
                        .position(x: boxRect.midX, y: boxRect.midY)
                        .shadow(color: .black.opacity(0.8), radius: 1)
                } else if isLoading {
                    LoadingSkeleton()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .task(
                id: PhotoImageLoadTaskID(
                    request: request,
                    scenePhase: scenePhase
                )
            ) {
                guard scenePhase == .active else { return }
                guard let request else {
                    image = nil
                    isLoading = false
                    return
                }
                if image == nil {
                    isLoading = true
                }
                for await update in photos.thumbnailUpdates(
                    for: request.assetIdentifier,
                    size: request.size
                ) {
                    guard !Task.isCancelled else { return }
                    image = update.image
                    if update.isFinal {
                        isLoading = false
                    }
                }
                guard !Task.isCancelled else { return }
                isLoading = false
            }
        }
        .clipped()
        .accessibilityLabel("감지된 캐릭터")
    }

}

struct PhotoImageLoadTaskID: Hashable {
    var request: PhotoThumbnailRequest?
    var scenePhase: ScenePhase
}

private struct CroppedHeadThumbnailContentID: Hashable {
    var request: PhotoThumbnailRequest?
    var headID: UUID
    var assetIdentifier: String
    var box: NormalizedBox
}

private struct CroppedHeadImageLoadTaskID: Hashable {
    var contentID: CroppedHeadThumbnailContentID
    var scenePhase: ScenePhase
}
