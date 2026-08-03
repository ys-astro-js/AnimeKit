import SwiftUI

struct CharacterDetailView: View {
    let store: AppStore
    let character: CharacterRecord
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: CharacterAssignmentRequest?
    @State private var isHeroMetadataVisible = true
    @State private var isSelecting = false
    @State private var selectedAssetIdentifiers = Set<String>()
    @State private var isRenameAlertPresented = false
    @State private var isSelectionDeletionConfirmationPresented = false
    @State private var proposedAlbumName = ""
    @State private var dragSelectionState: PhotoGridDragSelectionState<String>?
    @State private var usesToolbarAssignmentTransition = false
    @State private var stableHeroHeight: CGFloat?
    @State private var heroLayoutWidth: CGFloat?
    @Namespace private var toolbarTransitionNamespace
    private let assignmentTransitionID = "character-assignment"

    private var currentCharacter: CharacterRecord {
        store.characters.first(where: { $0.id == character.id }) ?? character
    }

    private var memberAssets: [CharacterAlbumAsset] {
        store.assetsByCharacterID[character.id, default: []]
    }

    private var photoBrowserItems: [PhotoBrowserItem] {
        memberAssets.map { asset in
            PhotoBrowserItem(
                id: asset.sourceHeadID,
                assetIdentifier: asset.assetIdentifier,
                title: currentCharacter.label,
                actionIDs: Set(asset.heads.map(\.id)),
                annotationHeads: store.headsByAssetIdentifier[
                    asset.assetIdentifier,
                    default: []
                ],
                highlightedCharacterID: currentCharacter.id,
                characterLabelsByID: store.characterLabelsByID,
                transitionCropRect: nil
            )
        }
    }

    private var heroAssetIdentifiers: [String] {
        let thumbnailAssetIdentifier = store.headsByID[
            currentCharacter.representativeHeadID
        ]?.assetIdentifier ?? currentCharacter.representativeAssetIdentifier
        return ([thumbnailAssetIdentifier] + memberAssets
            .map(\.assetIdentifier)
            .filter { $0 != thumbnailAssetIdentifier })
            .filter { !$0.isEmpty }
    }

    private var allAssetIdentifiers: Set<String> {
        Set(memberAssets.map(\.assetIdentifier))
    }

    private var areAllAssetsSelected: Bool {
        !allAssetIdentifiers.isEmpty
            && selectedAssetIdentifiers == allAssetIdentifiers
    }

    private var selectedHeadIDs: Set<UUID> {
        Set(
            memberAssets
                .filter { selectedAssetIdentifiers.contains($0.assetIdentifier) }
                .flatMap(\.heads)
                .map(\.id)
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let proposedHeroHeight = max(proxy.size.height / 2, 1)
            let heroHeight = stableHeroHeight ?? proposedHeroHeight
            CharacterPhotoCollection(
                photos: store.photos,
                assets: memberAssets,
                photoBrowserItems: photoBrowserItems,
                heroAssetIdentifiers: heroAssetIdentifiers,
                characterName: currentCharacter.label,
                isSelecting: isSelecting,
                width: proxy.size.width,
                heroHeight: heroHeight,
                displayScale: displayScale,
                selectedAssetIdentifiers: $selectedAssetIdentifiers,
                dragSelectionState: $dragSelectionState,
                photoBrowserRequest: $photoBrowserRequest,
                onHeroMetadataVisibilityChange: {
                    updateNavigationTitleVisibility(
                        isHeroMetadataVisible: $0
                    )
                }
            )
            .onAppear {
                if stableHeroHeight == nil {
                    stableHeroHeight = proposedHeroHeight
                    heroLayoutWidth = proxy.size.width
                }
            }
            .onChange(of: proxy.size.width) { _, width in
                guard !isSelecting else { return }
                updateHeroLayout(
                    width: width,
                    height: proxy.size.height
                )
            }
            .onChange(of: isSelecting) { _, isSelecting in
                guard !isSelecting else { return }
                updateHeroLayout(
                    width: proxy.size.width,
                    height: proxy.size.height
                )
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(
            isHeroMetadataVisible ? "" : currentCharacter.label
        )
        .navigationSubtitleIfAvailable(
            isHeroMetadataVisible
                ? ""
                : "\(memberAssets.count.formatted())개 항목"
        )
        .toolbarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            CharacterDetailToolbar(
                isSelecting: isSelecting,
                areAllAssetsSelected: areAllAssetsSelected,
                hasAssets: !memberAssets.isEmpty,
                selectedHeadIDs: selectedHeadIDs,
                selectedAssetIdentifiers: selectedAssetIdentifiers,
                isBusy: store.isBusy,
                assignmentTransitionID: assignmentTransitionID,
                transitionNamespace: toolbarTransitionNamespace,
                isDeletionConfirmationPresented:
                    $isSelectionDeletionConfirmationPresented,
                onToggleAllSelection: toggleAllSelection,
                onToggleSelecting: toggleSelecting,
                onRename: {
                    proposedAlbumName = currentCharacter.label
                    isRenameAlertPresented = true
                },
                onDeleteCharacter: deleteCharacter,
                onChangeCharacter: changeCharacter,
                onDeleteSelection: deleteSelection
            )
        }
        .photoBrowser(
            photos: store.photos,
            request: $photoBrowserRequest,
            onReanalyze: reanalyzeAsset,
            onDelete: deletePhotoBrowserItem
        ) { headIDs, onAssigned in
            CharacterAssignmentSheet(
                store: store,
                request: CharacterAssignmentRequest(
                    headIDs: headIDs,
                    purpose: .changeCharacter
                ),
                onAssigned: onAssigned
            )
        }
        .background {
            NavigationPopGestureControl(isDisabled: isSelecting)
                .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            if #available(iOS 26.0, *), usesToolbarAssignmentTransition {
                CharacterAssignmentSheet(store: store, request: request)
                    .navigationTransition(
                        .zoom(
                            sourceID: assignmentTransitionID,
                            in: toolbarTransitionNamespace
                        )
                    )
            } else {
                CharacterAssignmentSheet(store: store, request: request)
            }
        }
        .alert("앨범 이름 변경", isPresented: $isRenameAlertPresented) {
            TextField("앨범 이름", text: $proposedAlbumName)
            Button("취소", role: .cancel) {}
            Button("변경") {
                let label = proposedAlbumName
                Task {
                    _ = await store.renameCharacter(character.id, to: label)
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(
                proposedAlbumName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
            )
        } message: {
            Text("사진 앱의 앨범 이름도 함께 변경합니다.")
        }
        .onChange(of: store.characters.contains(where: { $0.id == character.id })) {
            _, isAvailable in
            if !isAvailable { dismiss() }
        }
        .onChange(of: allAssetIdentifiers) { _, availableIdentifiers in
            selectedAssetIdentifiers.formIntersection(availableIdentifiers)
            if availableIdentifiers.isEmpty {
                isSelecting = false
            }
        }
        .onChange(of: isSelecting) { _, _ in
            dragSelectionState = nil
        }
    }

    private func toggleAllSelection() {
        if areAllAssetsSelected {
            selectedAssetIdentifiers.removeAll()
        } else {
            selectedAssetIdentifiers = allAssetIdentifiers
        }
    }

    private func endSelecting() {
        isSelecting = false
        selectedAssetIdentifiers.removeAll()
    }

    private func updateHeroLayout(width: CGFloat, height: CGFloat) {
        guard heroLayoutWidth != width else { return }
        performWithoutAnimation {
            heroLayoutWidth = width
            stableHeroHeight = max(height / 2, 1)
        }
    }

    private func updateNavigationTitleVisibility(
        isHeroMetadataVisible: Bool
    ) {
        guard self.isHeroMetadataVisible != isHeroMetadataVisible else {
            return
        }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            self.isHeroMetadataVisible = isHeroMetadataVisible
        }
    }

    private func toggleSelecting() {
        withAnimation(reduceMotion ? nil : .snappy) {
            if isSelecting {
                endSelecting()
            } else {
                isSelecting = true
            }
        }
    }

    private func changeCharacter() {
        usesToolbarAssignmentTransition = true
        assignmentRequest = CharacterAssignmentRequest(
            headIDs: selectedHeadIDs,
            purpose: .changeCharacter
        )
    }

    private func deleteCharacter() {
        Task {
            if await store.deleteCharacterAlbum(character.id) {
                dismiss()
            }
        }
    }

    private func deleteSelection(_ action: SelectionDeletionAction) {
        switch action {
        case .character:
            let headIDs = selectedHeadIDs
            Task {
                if await store.reassignHeads(headIDs, to: nil).succeeded {
                    finishSelectionDeletion()
                }
            }
        case .photo:
            let assetIdentifiers = selectedAssetIdentifiers
            Task {
                if await store.deleteCharacterAssets(assetIdentifiers) {
                    finishSelectionDeletion()
                }
            }
        }
    }

    private func reanalyzeAsset(_ assetIdentifier: String) {
        Task {
            await store.reanalyzeAsset(assetIdentifier)
        }
    }

    private func deletePhotoBrowserItem(
        _ item: PhotoBrowserItem,
        action: PhotoBrowserDeletionAction
    ) async -> Bool {
        switch action {
        case .removeFromAlbum:
            return await store.reassignHeads(
                item.actionIDs,
                to: nil
            ).didChange
        case .removeFromReview:
            assertionFailure("캐릭터 앨범에서는 검토 목록 제거를 지원하지 않습니다.")
            return false
        case .deleteFromPhotoLibrary:
            return await store.deleteCharacterAssets([
                item.assetIdentifier,
            ])
        }
    }

    private func finishSelectionDeletion() {
        performWithoutAnimation {
            selectedAssetIdentifiers.removeAll()
            isSelecting = false
        }
    }
}
