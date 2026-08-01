import SwiftUI

struct CharacterPhotoCollection: View {
    let photos: any PhotoThumbnailProviding
    let assets: [CharacterAlbumAsset]
    let photoBrowserItems: [PhotoBrowserItem]
    let heroAssetIdentifiers: [String]
    let characterName: String
    let isSelecting: Bool
    let width: CGFloat
    let heroHeight: CGFloat
    let displayScale: CGFloat
    @Binding var selectedAssetIdentifiers: Set<String>
    @Binding var dragSelectionState: PhotoGridDragSelectionState<String>?
    @Binding var photoBrowserRequest: PhotoBrowserRequest?
    let onHeroMetadataVisibilityChange: (Bool) -> Void
    @State private var browserScrollTargetID: UUID?

    private let gridSpacing: CGFloat = 2
    private let gridGeometry = FixedColumnPhotoGridGeometry(
        columnCount: 3,
        spacing: 2
    )

    var body: some View {
        ScrollView {
            LazyVStack(spacing: gridSpacing) {
                CharacterHeroSlideshow(
                    photos: photos,
                    assetIdentifiers: heroAssetIdentifiers,
                    characterName: characterName,
                    imageCount: assets.count,
                    onMetadataVisibilityChange: onHeroMetadataVisibilityChange
                )
                .frame(width: width, height: heroHeight)

                if assets.isEmpty {
                    ContentUnavailableView(
                        "앨범이 비어 있습니다",
                        systemImage: "photo.stack"
                    )
                    .padding(.top, 80)
                } else {
                    photoGrid
                }
            }
        }
        .scrollPosition(id: $browserScrollTargetID, anchor: .center)
        .preheatPhotoThumbnails(
            targets: photoGridPreheatTargets,
            photos: photos
        )
        .activeCharacterTopScrollEdgeEffect()
    }

    private var photoGrid: some View {
        LazyVGrid(columns: gridGeometry.columns, spacing: gridSpacing) {
            ForEach(assets) { asset in
                SquarePhotoTransitionButton(
                    photos: photos,
                    assetIdentifier: asset.assetIdentifier,
                    sourceID: asset.sourceHeadID,
                    accessibilityLabel: "\(characterName) 사진 보기",
                    isSelecting: isSelecting,
                    isSelected: selectedAssetIdentifiers.contains(
                        asset.assetIdentifier
                    ),
                    onToggleSelection: {
                        toggleSelection(asset.assetIdentifier)
                    }
                ) { image in
                    photoBrowserRequest = PhotoBrowserRequest(
                        items: photoBrowserItems,
                        initialItemID: asset.sourceHeadID,
                        initialImage: image,
                        assetActionConfiguration: .characterAlbum,
                        onCurrentItemChange: { browserScrollTargetID = $0 }
                    )
                }
                .id(asset.sourceHeadID)
            }
        }
        .photoGridReorderingAnimation(itemIDs: assets.map(\.id))
        .scrollTargetLayout()
        .background {
            HorizontalPhotoSelectionInteraction(
                isEnabled: isSelecting,
                canBegin: { assetIndex(at: $0) != nil },
                onBegan: updateDragSelection,
                onChanged: updateDragSelection,
                onEnded: { dragSelectionState = nil }
            )
        }
        .padding(.bottom, gridSpacing)
    }

    private var photoGridPreheatTargets: [PhotoThumbnailPreheatTarget<String>] {
        assets.compactMap { asset in
            PhotoThumbnailPreheatTarget.square(
                id: asset.assetIdentifier,
                assetIdentifier: asset.assetIdentifier,
                geometry: gridGeometry,
                containerWidth: width,
                displayScale: displayScale
            )
        }
    }

    private func updateDragSelection(
        at location: PhotoGridSelectionLocation
    ) {
        guard isSelecting,
              let currentIndex = assetIndex(at: location),
              let update = PhotoGridDragSelectionState<String>.update(
                existing: dragSelectionState,
                currentIndex: currentIndex,
                itemIDs: assets.map(\.assetIdentifier),
                selection: selectedAssetIdentifiers
              ) else {
            return
        }
        dragSelectionState = update.state
        guard update.selection != selectedAssetIdentifiers else { return }
        performWithoutAnimation {
            selectedAssetIdentifiers = update.selection
        }
    }

    private func assetIndex(
        at location: PhotoGridSelectionLocation
    ) -> Int? {
        gridGeometry.itemIndex(at: location, itemCount: assets.count)
    }

    private func toggleSelection(_ assetIdentifier: String) {
        if selectedAssetIdentifiers.contains(assetIdentifier) {
            selectedAssetIdentifiers.remove(assetIdentifier)
        } else {
            selectedAssetIdentifiers.insert(assetIdentifier)
        }
    }
}

extension View {
    @ViewBuilder
    func navigationSubtitleIfAvailable(_ subtitle: String) -> some View {
        if #available(iOS 26.0, *) {
            navigationSubtitle(subtitle)
        } else {
            self
        }
    }

    @ViewBuilder
    func activeCharacterTopScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.automatic, for: .top)
                .scrollEdgeEffectHidden(false, for: .top)
        } else {
            self
        }
    }
}
