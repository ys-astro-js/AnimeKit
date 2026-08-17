import CryptoKit
import OSLog
import SwiftUI
import UIKit

struct CharacterAlbumThumbnailRequest: Hashable, Sendable {
    private static let outputPixelSize = CGSize(width: 600, height: 540)
    private static let sourceSizeIncrement: CGFloat = 64

    let assetIdentifier: String
    let headID: UUID?
    let crop: NormalizedBox?

    init?(
        character: CharacterRecord,
        representativeHead: HeadDetection?
    ) {
        let assetIdentifier = representativeHead?.assetIdentifier
            ?? character.representativeAssetIdentifier
        guard !assetIdentifier.isEmpty else { return nil }
        self.assetIdentifier = assetIdentifier
        headID = representativeHead?.id
        crop = representativeHead?.box
    }

    var sourcePixelSize: CGSize {
        guard let crop else { return Self.outputPixelSize }
        let cropWidth = CGFloat(crop.maxX - crop.minX)
        let cropHeight = CGFloat(crop.maxY - crop.minY)
        guard cropWidth > 0, cropHeight > 0 else {
            return Self.outputPixelSize
        }
        return CGSize(
            width: Self.roundedSourceDimension(
                Self.outputPixelSize.width / cropWidth
            ),
            height: Self.roundedSourceDimension(
                Self.outputPixelSize.height / cropHeight
            )
        )
    }

    var filename: String {
        let digest = SHA256.hash(data: Data(cacheIdentity.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    private var cacheIdentity: String {
        let headIdentity = headID?.uuidString ?? "full"
        let cropIdentity = crop.map {
            "\($0.minX.bitPattern)-\($0.minY.bitPattern)-"
                + "\($0.maxX.bitPattern)-\($0.maxY.bitPattern)"
        } ?? "none"
        return "v1|\(assetIdentifier)|\(headIdentity)|\(cropIdentity)"
    }

    private static func roundedSourceDimension(_ value: CGFloat) -> CGFloat {
        (value / sourceSizeIncrement).rounded(.up) * sourceSizeIncrement
    }
}

actor CharacterAlbumThumbnailCache {
    static let shared = CharacterAlbumThumbnailCache()
    nonisolated private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "AnimeKit",
        category: "CharacterAlbumThumbnailCache"
    )

    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        cache.totalCostLimit = 128 * 1_024 * 1_024
        return cache
    }()
    private let directoryURL = URL.cachesDirectory
        .appending(path: "CharacterAlbumThumbnails", directoryHint: .isDirectory)
        .appending(path: "v1", directoryHint: .isDirectory)
    private var inFlightLoads: [String: Task<UIImage?, Never>] = [:]

    func image(
        for request: CharacterAlbumThumbnailRequest,
        photos: any PhotoThumbnailProviding,
        priority: TaskPriority = .userInitiated
    ) async -> UIImage? {
        let key = request.filename as NSString
        if let cached = memoryCache.object(forKey: key) {
            return cached
        }
        if let inFlight = inFlightLoads[request.filename] {
            return await inFlight.value
        }

        let directoryURL = directoryURL
        let task = Task(priority: priority) {
            await Self.loadOrCreateImage(
                for: request,
                directoryURL: directoryURL,
                photos: photos
            )
        }
        inFlightLoads[request.filename] = task
        let loaded = await task.value
        inFlightLoads[request.filename] = nil
        if let loaded {
            memoryCache.setObject(
                loaded,
                forKey: key,
                cost: Self.memoryCost(of: loaded)
            )
        }
        return loaded
    }

    func cachedImages(
        for requests: [CharacterAlbumThumbnailRequest]
    ) async -> [CharacterAlbumThumbnailRequest: UIImage] {
        var images: [CharacterAlbumThumbnailRequest: UIImage] = [:]
        for request in requests {
            guard !Task.isCancelled else { return images }
            let key = request.filename as NSString
            if let cached = memoryCache.object(forKey: key) {
                images[request] = cached
                continue
            }
            guard let cached = await Self.loadCachedImage(
                for: request,
                directoryURL: directoryURL
            ) else {
                continue
            }
            memoryCache.setObject(
                cached,
                forKey: key,
                cost: Self.memoryCost(of: cached)
            )
            images[request] = cached
        }
        return images
    }

    func preheat(
        _ requests: [CharacterAlbumThumbnailRequest],
        keeping validRequests: [CharacterAlbumThumbnailRequest],
        photos: any PhotoThumbnailProviding,
        removesObsoleteFiles: Bool
    ) async {
        let validFilenames = Set(validRequests.map(\.filename))
        if removesObsoleteFiles {
            removeObsoleteFiles(keeping: validFilenames)
        }
        for request in requests {
            guard !Task.isCancelled else { return }
            _ = await image(
                for: request,
                photos: photos,
                priority: .utility
            )
        }
        if removesObsoleteFiles {
            removeObsoleteFiles(keeping: validFilenames)
        }
    }

    private func removeObsoleteFiles(keeping filenames: Set<String>) {
        do {
            let files = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: nil
            )
            for file in files where !filenames.contains(file.lastPathComponent) {
                try FileManager.default.removeItem(at: file)
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return
        } catch {
            Self.logger.error(
                "캐릭터 앨범 썸네일 캐시 정리에 실패했습니다. error=\(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private nonisolated static func loadOrCreateImage(
        for request: CharacterAlbumThumbnailRequest,
        directoryURL: URL,
        photos: any PhotoThumbnailProviding
    ) async -> UIImage? {
        if let cached = await loadCachedImage(
            for: request,
            directoryURL: directoryURL
        ) {
            return cached
        }

        guard let source = await photos.thumbnail(
            for: request.assetIdentifier,
            size: request.sourcePixelSize
        ), !Task.isCancelled else {
            return nil
        }

        let image: UIImage?
        if let crop = request.crop {
            image = await Task.detached(priority: .userInitiated) {
                autoreleasepool {
                    try? ImageTensorFactory.croppedImage(
                        image: source,
                        normalizedBox: crop
                    )
                }
            }.value
        } else {
            image = source
        }
        guard let image, !Task.isCancelled else { return nil }
        let fileURL = directoryURL.appending(path: request.filename)

        do {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
            if let data = image.jpegData(compressionQuality: 0.88) {
                try data.write(to: fileURL, options: .atomic)
            }
        } catch {
            Self.logger.error(
                "캐릭터 앨범 썸네일 캐시 저장에 실패했습니다. error=\(error.localizedDescription, privacy: .public)"
            )
        }
        return image
    }

    private nonisolated static func loadCachedImage(
        for request: CharacterAlbumThumbnailRequest,
        directoryURL: URL
    ) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            let fileURL = directoryURL.appending(path: request.filename)
            guard let data = try? Data(
                contentsOf: fileURL,
                options: .mappedIfSafe
            ) else {
                return nil
            }
            return UIImage(data: data)
        }.value
    }

    private nonisolated static func memoryCost(of image: UIImage) -> Int {
        image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
    }
}

struct CharacterAlbumCard: View {
    let photos: any PhotoThumbnailProviding
    let character: CharacterRecord
    let representativeHead: HeadDetection?
    let preloadedImage: UIImage?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?
    @State private var isLoading = true

    private var thumbnailRequest: CharacterAlbumThumbnailRequest? {
        CharacterAlbumThumbnailRequest(
            character: character,
            representativeHead: representativeHead
        )
    }

    private var displayedImage: UIImage? {
        image ?? preloadedImage
    }

    private var transitionAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.25)
    }

    var body: some View {
        thumbnail
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 180)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                nameOverlay
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(character.label)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if thumbnailRequest == nil {
            CharacterImagePlaceholder()
        } else {
            ZStack {
                LoadingSkeleton()
                    .opacity(displayedImage == nil && isLoading ? 1 : 0)

                if let displayedImage {
                    Image(uiImage: displayedImage)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }

                if displayedImage == nil && !isLoading {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
            .animation(
                transitionAnimation,
                value: displayedImage != nil
            )
            .animation(transitionAnimation, value: isLoading)
            .task(
                id: CharacterAlbumThumbnailLoadTaskID(
                    request: thumbnailRequest,
                    scenePhase: scenePhase
                )
            ) {
                guard scenePhase == .active,
                      let thumbnailRequest else {
                    return
                }
                if displayedImage == nil {
                    isLoading = true
                }
                let loaded = await CharacterAlbumThumbnailCache.shared.image(
                    for: thumbnailRequest,
                    photos: photos
                )
                guard !Task.isCancelled else { return }
                image = loaded
                isLoading = false
            }
            .onChange(of: thumbnailRequest) { _, _ in
                image = nil
                isLoading = true
            }
        }
    }

    private var nameOverlay: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )

            Text(verbatim: character.label)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(
                    minWidth: 0,
                    maxWidth: .infinity,
                    minHeight: 0,
                    maxHeight: .infinity,
                    alignment: .bottomLeading
                )
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
                .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
        }
        .frame(height: 72)
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

private struct CharacterAlbumThumbnailLoadTaskID: Hashable {
    let request: CharacterAlbumThumbnailRequest?
    let scenePhase: ScenePhase
}
