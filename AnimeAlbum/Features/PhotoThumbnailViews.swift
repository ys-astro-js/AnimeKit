import SwiftUI
import UIKit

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

    func sourceSize(for crop: NormalizedBox) -> CGSize {
        let cropWidth = CGFloat(crop.maxX - crop.minX)
        let cropHeight = CGFloat(crop.maxY - crop.minY)
        guard cropWidth > 0, cropHeight > 0 else { return size }
        return CGSize(
            width: CGFloat(pixelWidth) / cropWidth,
            height: CGFloat(pixelHeight) / cropHeight
        )
    }

    func cacheKey(for id: UUID) -> NSString {
        "\(id.uuidString):\(pixelWidth)x\(pixelHeight)" as NSString
    }
}

struct PhotoThumbnailView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let request = PhotoThumbnailRequest(
                assetIdentifier: assetIdentifier,
                viewSize: proxy.size,
                displayScale: displayScale
            )
            ZStack {
                Rectangle().fill(.quaternary)
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { ProgressView() }
            }
            .task(id: request) {
                guard let request else {
                    image = nil
                    return
                }
                image = await photos.thumbnail(
                    for: request.assetIdentifier,
                    size: request.size
                )
            }
        }
        .clipped()
    }
}

struct CroppedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    var onSourceImageLoaded: ((UIImage) -> Void)? = nil
    var onCroppedImageLoaded: ((UIImage) -> Void)? = nil
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var isLoading = true
    private static let croppedImageCache = NSCache<NSString, UIImage>()

    var body: some View {
        GeometryReader { proxy in
            let request = PhotoThumbnailRequest(
                assetIdentifier: head.assetIdentifier,
                viewSize: proxy.size,
                displayScale: displayScale
            )
            ZStack {
                Rectangle().fill(.quaternary)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if isLoading {
                    ProgressView()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .task(id: request) {
                guard let request else {
                    image = nil
                    isLoading = false
                    return
                }
                await loadImage(request: request)
            }
        }
        .clipped()
        .accessibilityLabel("캐릭터 크롭")
    }

    @MainActor
    private func loadImage(request: PhotoThumbnailRequest) async {
        image = nil
        isLoading = true
        let cacheKey = request.cacheKey(for: head.id)
        if let cached = Self.croppedImageCache.object(forKey: cacheKey) {
            image = cached
            onCroppedImageLoaded?(cached)
            isLoading = false
            guard onSourceImageLoaded != nil else { return }
        }
        guard let source = await photos.thumbnail(
            for: request.assetIdentifier,
            size: request.sourceSize(for: head.box)
        ), !Task.isCancelled else {
            isLoading = false
            return
        }
        onSourceImageLoaded?(source)
        if image != nil { return }
        let box = head.box
        let croppedImage = await Task.detached(priority: .userInitiated) {
            autoreleasepool {
                try? ImageTensorFactory.croppedImage(
                    image: source,
                    normalizedBox: box
                )
            }
        }.value
        guard !Task.isCancelled else { return }
        image = croppedImage
        if let croppedImage {
            Self.croppedImageCache.setObject(croppedImage, forKey: cacheKey)
            onCroppedImageLoaded?(croppedImage)
        }
        isLoading = false
    }
}

struct DetectedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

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
                } else {
                    ProgressView().tint(.white)
                }
            }
            .task(id: request) {
                guard let request else {
                    image = nil
                    return
                }
                image = await photos.thumbnail(
                    for: request.assetIdentifier,
                    size: request.size
                )
            }
        }
        .clipped()
        .accessibilityLabel("감지된 캐릭터")
    }

}
