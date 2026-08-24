import SwiftUI
import UIKit

struct CharacterHeroSlideshow: View {
    let photos: any PhotoThumbnailProviding
    let assetIdentifiers: [String]
    let characterName: String
    let imageCount: Int
    let onMetadataVisibilityChange: (Bool) -> Void
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var currentIndex = 0
    @State private var incomingIndex: Int?
    @State private var crossfadeProgress = 0.0
    @State private var images: [String: UIImage] = [:]
    @State private var isLoading = true
    @State private var playingAssetIdentifiers: [String] = []

    private var currentAssetIdentifier: String? {
        guard assetIdentifiers.indices.contains(currentIndex) else { return nil }
        return assetIdentifiers[currentIndex]
    }

    private var incomingAssetIdentifier: String? {
        guard let incomingIndex,
              assetIdentifiers.indices.contains(incomingIndex) else {
            return nil
        }
        return assetIdentifiers[incomingIndex]
    }

    var body: some View {
        GeometryReader { proxy in
            let request = PhotoThumbnailRequest(
                assetIdentifier: assetIdentifiers.first ?? "",
                viewSize: proxy.size,
                displayScale: displayScale
            )
            let taskID = CharacterHeroSlideshowTaskID(
                assetIdentifiers: assetIdentifiers,
                request: request,
                reduceMotion: reduceMotion,
                scenePhase: scenePhase
            )
            ZStack {
                Rectangle()
                    .fill(.quaternary)

                if assetIdentifiers.isEmpty {
                    CharacterImagePlaceholder()
                } else if let currentAssetIdentifier,
                   let image = images[currentAssetIdentifier] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height,
                            alignment: .top
                        )
                        .clipped()
                } else if isLoading {
                    LoadingSkeleton()
                } else {
                    CharacterImagePlaceholder()
                }

                if let incomingAssetIdentifier,
                   let image = images[incomingAssetIdentifier] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height,
                            alignment: .top
                        )
                        .clipped()
                        .opacity(crossfadeProgress)
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 0) {
                    Spacer()

                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: characterName)
                            .font(.largeTitle.bold())
                            .lineLimit(2)

                        Text("\(imageCount.formatted())개 항목")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    .onScrollVisibilityChange(
                        threshold: 0.01,
                        onMetadataVisibilityChange
                    )
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .task(id: taskID) {
                guard scenePhase == .active else { return }
                guard let request else {
                    images.removeAll()
                    isLoading = false
                    return
                }
                await playSlideshow(
                    requestSize: request.size,
                    reduceMotion: reduceMotion
                )
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(characterName)
        .accessibilityValue("\(imageCount)개 항목")
    }

    @MainActor
    private func playSlideshow(
        requestSize: CGSize,
        reduceMotion: Bool
    ) async {
        performWithoutAnimation {
            incomingIndex = nil
            crossfadeProgress = 0
            if playingAssetIdentifiers != assetIdentifiers
                || !assetIdentifiers.indices.contains(currentIndex) {
                currentIndex = 0
                images.removeAll(keepingCapacity: true)
                playingAssetIdentifiers = assetIdentifiers
            }
        }
        guard !assetIdentifiers.isEmpty else {
            isLoading = false
            return
        }
        if images[assetIdentifiers[currentIndex]] == nil {
            isLoading = true
        }

        await loadImage(at: currentIndex, requestSize: requestSize)
        guard !Task.isCancelled else { return }
        isLoading = false
        guard !reduceMotion, assetIdentifiers.count > 1 else { return }

        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }

            retainOnlyCurrentImage()
            let nextIndex = (currentIndex + 1) % assetIdentifiers.count
            await loadImage(at: nextIndex, requestSize: requestSize)
            guard !Task.isCancelled,
                  images[assetIdentifiers[nextIndex]] != nil else {
                continue
            }

            incomingIndex = nextIndex
            withAnimation(.easeInOut(duration: 0.8)) {
                crossfadeProgress = 1
            }

            do {
                try await Task.sleep(for: .milliseconds(800))
            } catch {
                return
            }

            performWithoutAnimation {
                currentIndex = nextIndex
                incomingIndex = nil
                crossfadeProgress = 0
                retainOnlyCurrentImage()
            }
        }
    }

    @MainActor
    private func loadImage(
        at index: Int,
        requestSize: CGSize
    ) async {
        guard assetIdentifiers.indices.contains(index) else { return }
        let identifier = assetIdentifiers[index]
        guard images[identifier] == nil else { return }

        let image = await photos.thumbnail(
            for: identifier,
            size: requestSize
        )
        guard !Task.isCancelled, let image else { return }
        images[identifier] = image
    }

    @MainActor
    private func retainOnlyCurrentImage() {
        guard let currentAssetIdentifier else {
            images.removeAll(keepingCapacity: true)
            return
        }
        images = images[currentAssetIdentifier].map {
            [currentAssetIdentifier: $0]
        } ?? [:]
    }
}

private struct CharacterHeroSlideshowTaskID: Hashable {
    let assetIdentifiers: [String]
    let request: PhotoThumbnailRequest?
    let reduceMotion: Bool
    let scenePhase: ScenePhase
}

struct SquarePhotoTransitionButton: View {
    let photos: any PhotoThumbnailProviding
    let assetIdentifier: String
    let sourceID: UUID
    let accessibilityLabel: String
    let isSelecting: Bool
    let isSelected: Bool
    let onToggleSelection: () -> Void
    let onOpen: (UIImage?) -> Void
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @State private var transitionImage: UIImage?
    @State private var isLoading = true

    init(
        photos: any PhotoThumbnailProviding,
        assetIdentifier: String,
        sourceID: UUID,
        accessibilityLabel: String,
        isSelecting: Bool = false,
        isSelected: Bool = false,
        onToggleSelection: @escaping () -> Void = {},
        onOpen: @escaping (UIImage?) -> Void
    ) {
        self.photos = photos
        self.assetIdentifier = assetIdentifier
        self.sourceID = sourceID
        self.accessibilityLabel = accessibilityLabel
        self.isSelecting = isSelecting
        self.isSelected = isSelected
        self.onToggleSelection = onToggleSelection
        self.onOpen = onOpen
    }

    var body: some View {
        Button {
            if isSelecting {
                onToggleSelection()
            } else {
                onOpen(transitionImage)
            }
        } label: {
            GeometryReader { proxy in
                let request = PhotoThumbnailRequest(
                    assetIdentifier: assetIdentifier,
                    viewSize: proxy.size,
                    displayScale: displayScale
                )
                ZStack {
                    Rectangle().fill(.quaternary)
                    if let transitionImage {
                        Image(uiImage: transitionImage)
                            .resizable()
                            .scaledToFill()
                    } else if isLoading {
                        LoadingSkeleton()
                    } else {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .overlay {
                    PhotoBrowserThumbnailSource(
                        id: sourceID,
                        image: transitionImage,
                        cornerRadius: 4
                    )
                    .allowsHitTesting(false)
                }
                .overlay {
                    SelectionThumbnailOverlay(
                        isSelected: isSelecting && isSelected
                    )
                }
                .task(
                    id: PhotoImageLoadTaskID(
                        request: request,
                        scenePhase: scenePhase
                    )
                ) {
                    guard scenePhase == .active else { return }
                    guard let request else {
                        transitionImage = nil
                        isLoading = false
                        return
                    }
                    if transitionImage == nil {
                        isLoading = true
                    }
                    for await update in photos.thumbnailUpdates(
                        for: request.assetIdentifier,
                        size: request.size
                    ) {
                        guard !Task.isCancelled else { return }
                        transitionImage = update.image
                        if update.isFinal {
                            isLoading = false
                        }
                    }
                    guard !Task.isCancelled else { return }
                    isLoading = false
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoAnimationSelectionButtonStyle())
        .accessibilityLabel(
            isSelecting
                ? (isSelected ? "사진 선택 해제" : "사진 선택")
                : accessibilityLabel
        )
    }
}
