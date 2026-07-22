import SwiftUI
import UIKit

struct PhotoThumbnailView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { ProgressView() }
        }
        .clipped()
        .task(id: assetIdentifier) { image = await photos.thumbnail(for: assetIdentifier, size: CGSize(width: 500, height: 500)) }
    }
}

struct CroppedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    var onSourceImageLoaded: ((UIImage) -> Void)? = nil
    var onCroppedImageLoaded: ((UIImage) -> Void)? = nil
    @State private var image: UIImage?
    @State private var isLoading = true
    private static let croppedImageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        cache.totalCostLimit = 128 * 1_024 * 1_024
        return cache
    }()

    var body: some View {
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
        .clipped()
        .task(id: head.id) {
            image = nil
            isLoading = true
            let cacheKey = head.id.uuidString as NSString
            if let cached = Self.croppedImageCache.object(forKey: cacheKey) {
                image = cached
                onCroppedImageLoaded?(cached)
                isLoading = false
                guard onSourceImageLoaded != nil else { return }
            }
            guard let source = await photos.thumbnail(
                for: head.assetIdentifier,
                size: CGSize(width: 900, height: 900)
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
                let pixelCount = croppedImage.cgImage.map {
                    $0.width * $0.height
                } ?? 0
                Self.croppedImageCache.setObject(
                    croppedImage,
                    forKey: cacheKey,
                    cost: pixelCount * 4
                )
                onCroppedImageLoaded?(croppedImage)
            }
            isLoading = false
        }
        .accessibilityLabel("캐릭터 크롭")
    }
}

struct DetectedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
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
        }
        .clipped()
        .task(id: head.id) {
            image = await photos.thumbnail(for: head.assetIdentifier, size: CGSize(width: 700, height: 700))
        }
        .accessibilityLabel("감지된 캐릭터")
    }

}
