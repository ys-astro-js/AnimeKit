import SwiftUI
import UIKit

struct CharacterAlbumAsset: Identifiable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
}

struct CharacterDetailView: View {
    let store: AppStore
    let character: CharacterRecord
    @Environment(\.dismiss) private var dismiss
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: HeadAssignmentRequest?
    @State private var showsNavigationTitle = false
    private let gridSpacing: CGFloat = 2
    private let navigationTitleRevealProgress: CGFloat = 0.72

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: gridSpacing),
            count: 3
        )
    }

    private var memberAssets: [CharacterAlbumAsset] {
        var assetOrder: [String] = []
        var headsByAsset: [String: [HeadDetection]] = [:]

        for head in store.headsByCharacterID[character.id, default: []] {
            if headsByAsset[head.assetIdentifier] == nil {
                assetOrder.append(head.assetIdentifier)
            }
            headsByAsset[head.assetIdentifier, default: []].append(head)
        }

        return assetOrder.compactMap { assetIdentifier in
            guard let heads = headsByAsset[assetIdentifier] else { return nil }
            return CharacterAlbumAsset(
                assetIdentifier: assetIdentifier,
                heads: heads
            )
        }
    }

    private var photoBrowserItems: [PhotoBrowserItem] {
        memberAssets.compactMap { asset in
            guard let sourceID = asset.heads.first?.id else { return nil }
            return PhotoBrowserItem(
                id: sourceID,
                assetIdentifier: asset.assetIdentifier,
                title: character.label,
                actionIDs: Set(asset.heads.map(\.id)),
                annotationHeads: asset.heads,
                transitionCropRect: nil
            )
        }
    }

    private var heroAssetIdentifiers: [String] {
        let identifiers = memberAssets.map(\.assetIdentifier)
        return identifiers.isEmpty
            ? [character.representativeAssetIdentifier]
            : identifiers
    }

    var body: some View {
        GeometryReader { proxy in
            let heroHeight = max(proxy.size.height / 2, 1)

            ScrollView {
                LazyVStack(spacing: gridSpacing) {
                    CharacterHeroSlideshow(
                        photos: store.photos,
                        assetIdentifiers: heroAssetIdentifiers,
                        characterName: character.label,
                        imageCount: memberAssets.count
                    )
                    .frame(
                        width: proxy.size.width,
                        height: heroHeight
                    )

                    if memberAssets.isEmpty {
                        ContentUnavailableView(
                            "앨범이 비어 있습니다",
                            systemImage: "photo.stack"
                        )
                        .padding(.top, 80)
                    } else {
                        LazyVGrid(columns: columns, spacing: gridSpacing) {
                            ForEach(memberAssets) { asset in
                                if let sourceID = asset.heads.first?.id {
                                    SquarePhotoTransitionButton(
                                        photos: store.photos,
                                        assetIdentifier: asset.assetIdentifier,
                                        sourceID: sourceID,
                                        accessibilityLabel: "\(character.label) 사진 보기"
                                    ) { image in
                                        photoBrowserRequest = PhotoBrowserRequest(
                                            items: photoBrowserItems,
                                            initialItemID: sourceID,
                                            initialImage: image
                                        )
                                    }
                                }
                            }
                        }
                        .padding(.bottom, gridSpacing)
                    }
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let offset = max(
                    0,
                    geometry.contentOffset.y + geometry.contentInsets.top
                )
                return offset / heroHeight >= navigationTitleRevealProgress
            } action: { _, shouldShowTitle in
                guard showsNavigationTitle != shouldShowTitle else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    showsNavigationTitle = shouldShowTitle
                }
            }
            .controlsTopScrollEdgeEffect(
                isHidden: !showsNavigationTitle
            )
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(
            showsNavigationTitle ? .visible : .hidden,
            for: .navigationBar
        )
        .toolbar {
            ToolbarItem(placement: .principal) {
                if showsNavigationTitle {
                    Text(verbatim: character.label)
                        .font(.headline)
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                assignmentRequest = HeadAssignmentRequest(headIDs: headIDs)
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            HeadAssignmentSheet(store: store, request: request)
        }
        .onChange(of: store.characters.contains(where: { $0.id == character.id })) {
            _, isAvailable in
            if !isAvailable { dismiss() }
        }
    }
}

private extension View {
    @ViewBuilder
    func controlsTopScrollEdgeEffect(isHidden: Bool) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(isHidden, for: .top)
        } else {
            self
        }
    }
}

private struct CharacterHeroSlideshow: View {
    let photos: any PhotoLibraryService
    let assetIdentifiers: [String]
    let characterName: String
    let imageCount: Int
    @State private var currentIndex = 0
    @State private var images: [String: UIImage] = [:]

    private var currentAssetIdentifier: String? {
        guard assetIdentifiers.indices.contains(currentIndex) else { return nil }
        return assetIdentifiers[currentIndex]
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle()
                    .fill(.quaternary)

                if let currentAssetIdentifier,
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
                        .id(currentAssetIdentifier)
                        .transition(.opacity)
                } else {
                    ProgressView()
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 4) {
                    Spacer()

                    Text(verbatim: characterName)
                        .font(.largeTitle.bold())
                        .lineLimit(2)

                    Text("이미지 \(imageCount.formatted())장")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(characterName)
        .accessibilityValue("이미지 \(imageCount)장")
        .task(id: assetIdentifiers) {
            await playSlideshow()
        }
    }

    @MainActor
    private func playSlideshow() async {
        currentIndex = 0
        images.removeAll(keepingCapacity: true)
        guard !assetIdentifiers.isEmpty else { return }

        await loadImage(at: currentIndex)
        guard assetIdentifiers.count > 1 else { return }

        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }

            let nextIndex = (currentIndex + 1) % assetIdentifiers.count
            await loadImage(at: nextIndex)
            guard !Task.isCancelled else { return }

            withAnimation(.easeInOut(duration: 0.65)) {
                currentIndex = nextIndex
            }
        }
    }

    @MainActor
    private func loadImage(at index: Int) async {
        guard assetIdentifiers.indices.contains(index) else { return }
        let identifier = assetIdentifiers[index]
        guard images[identifier] == nil else { return }

        let image = await photos.thumbnail(
            for: identifier,
            size: CGSize(width: 1_600, height: 1_600)
        )
        guard !Task.isCancelled, let image else { return }
        images[identifier] = image
    }
}

struct SquarePhotoTransitionButton: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    let sourceID: UUID
    let accessibilityLabel: String
    let onOpen: (UIImage?) -> Void
    @State private var transitionImage: UIImage?

    var body: some View {
        Button {
            onOpen(transitionImage)
        } label: {
            GeometryReader { proxy in
                ZStack {
                    Rectangle().fill(.quaternary)
                    if let transitionImage {
                        Image(uiImage: transitionImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ProgressView()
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
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .task(id: assetIdentifier) {
            transitionImage = await photos.thumbnail(
                for: assetIdentifier,
                size: CGSize(width: 900, height: 900)
            )
        }
    }
}
