import SwiftUI

struct UnresolvedClusterDetailView: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    let cluster: ClusterResult
    @State private var selectedHeadIDs: Set<UUID> = []
    @State private var isSelecting = false
    @State private var isAddCharacterSheetPresented = false
    @State private var isDeleteConfirmationPresented = false
    @State private var characterPickerRequest: CharacterAssignmentRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var dragSelectionState: PhotoGridDragSelectionState<UUID>?
    @State private var browserScrollTargetID: UUID?
    @State private var retainedHeadIDs: Set<UUID>?
    @State private var isRegisteringCharacter = false
    @State private var hasRequestedDismissal = false

    init(store: AppStore, cluster: ClusterResult) {
        self.store = store
        self.cluster = cluster
        // Cluster IDs are regenerated after reclustering, so keep this
        // destination anchored to the members that originally opened it.
        _retainedHeadIDs = State(initialValue: Set(cluster.headIDs))
    }

    private var anchorHeadIDs: Set<UUID> {
        retainedHeadIDs ?? Set(cluster.headIDs)
    }

    private var activeCluster: ClusterResult? {
        cluster(mostOverlapping: anchorHeadIDs)
    }

    private var activeClusterID: Int {
        activeCluster?.id ?? cluster.id
    }

    private var members: [HeadDetection] {
        let currentCluster = activeCluster
        let headIDs = currentCluster?.headIDs
            ?? cluster.headIDs.filter(anchorHeadIDs.contains)
        let availableMembers: [HeadDetection] = headIDs.compactMap { headID in
            guard let head = store.headsByID[headID],
                  head.characterID == nil else {
                return nil
            }
            return head
        }
        return UnresolvedClustering.membersFarthestFromCenter(
            availableMembers,
            centerEmbedding: currentCluster?.mergedEmbedding
                ?? cluster.mergedEmbedding
        )
    }

    private var allHeadIDs: Set<UUID> {
        Set(members.map(\.id))
    }

    private var targetHeadIDs: Set<UUID> {
        isSelecting ? selectedHeadIDs : allHeadIDs
    }

    private var areAllHeadsSelected: Bool {
        !allHeadIDs.isEmpty && selectedHeadIDs == allHeadIDs
    }

    private var suggestedCharacter: CharacterRecord? {
        let characterMatch = activeCluster?.characterMatch
            ?? (retainedHeadIDs == nil ? cluster.characterMatch : nil)
        guard let characterID = characterMatch?.characterID else {
            return nil
        }
        return store.characters.first { $0.id == characterID }
    }

    private var photoBrowserItems: [PhotoBrowserItem] {
        members.map { head in
            PhotoBrowserItem(
                id: head.id,
                assetIdentifier: head.assetIdentifier,
                title: "검토 필요",
                actionIDs: [head.id],
                annotationHeads: [head],
                transitionCropRect: head.box.cgRect
            )
        }
    }

    var body: some View {
        GeometryReader { proxy in
            UnresolvedHeadGrid(
                photos: store.photos,
                members: members,
                isSelecting: isSelecting,
                width: proxy.size.width,
                displayScale: displayScale,
                selectedHeadIDs: $selectedHeadIDs,
                dragSelectionState: $dragSelectionState,
                browserScrollTargetID: $browserScrollTargetID,
                onOpen: { head, image in
                    photoBrowserRequest = PhotoBrowserRequest(
                        items: photoBrowserItems,
                        initialItemID: head.id,
                        initialImage: image,
                        assetActionConfiguration: .unresolvedReview,
                        onCurrentItemChange: {
                            browserScrollTargetID = $0
                        }
                    )
                }
            )
        }
        .scrollDismissesKeyboard(.interactively)
        .activeTopScrollEdgeEffect()
        .suggestedCharacterNavigationTitle(suggestedCharacter?.label)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            UnresolvedClusterToolbar(
                isSelecting: isSelecting,
                areAllHeadsSelected: areAllHeadsSelected,
                hasHeads: !allHeadIDs.isEmpty,
                headCount: allHeadIDs.count,
                hasSuggestedCharacter: suggestedCharacter != nil,
                hasCharacters: !store.characters.isEmpty,
                targetHeadIDs: targetHeadIDs,
                selectedHeadIDs: selectedHeadIDs,
                isBusy: store.isBusy,
                isDeleteConfirmationPresented: $isDeleteConfirmationPresented,
                onToggleAllSelection: toggleAllSelection,
                onToggleSelecting: toggleSelecting,
                onAcceptSuggestedCharacter: acceptSuggestedCharacter,
                onAddCharacter: presentAddCharacterSheet,
                onMove: presentCharacterPicker,
                onSplit: splitSelection,
                onDelete: deleteSelection
            )
        }
        .photoBrowser(
            photos: store.photos,
            request: $photoBrowserRequest,
            onReanalyze: reanalyzeAsset,
            onDelete: deletePhotoBrowserItem
        ) { headIDs, onAssigned in
            let request = CharacterAssignmentRequest(
                headIDs: headIDs,
                purpose: .addToExistingAlbum(clusterID: activeClusterID)
            )
            return CharacterAssignmentSheet(
                store: store,
                request: request,
                onAssigned: onAssigned
            )
        }
        .sheet(item: $characterPickerRequest) { request in
            CharacterAssignmentSheet(
                store: store,
                request: request
            ) { _ in
                finishOrganization(removing: request.headIDs)
            }
        }
        .sheet(isPresented: $isAddCharacterSheetPresented) {
            AddCharacterSheet(
                store: store,
                headIDs: targetHeadIDs
            ) { label in
                await registerCluster(label: label)
            }
        }
        .onChange(of: allHeadIDs) { _, availableHeadIDs in
            selectedHeadIDs.formIntersection(availableHeadIDs)
            if availableHeadIDs.isEmpty, !isRegisteringCharacter {
                dismissDetail()
            }
        }
        .onChange(of: isSelecting) { _, _ in
            dragSelectionState = nil
        }
    }

    private func toggleSelecting() {
        withAnimation(reduceMotion ? nil : .snappy) {
            isSelecting.toggle()
            selectedHeadIDs.removeAll()
        }
    }

    private func toggleAllSelection() {
        performWithoutAnimation {
            if areAllHeadsSelected {
                selectedHeadIDs.removeAll()
            } else {
                selectedHeadIDs = allHeadIDs
            }
        }
    }

    private func acceptSuggestedCharacter() {
        guard let characterID = suggestedCharacter?.id else { return }
        let headIDs = allHeadIDs

        Task {
            if await store.assignUnresolvedCluster(
                activeClusterID,
                headIDs: headIDs,
                to: characterID
            ).succeeded {
                dismissDetail()
            }
        }
    }

    private func presentAddCharacterSheet() {
        isAddCharacterSheetPresented = true
    }

    private func presentCharacterPicker() {
        characterPickerRequest = selectionRequest()
    }

    private func selectionRequest() -> CharacterAssignmentRequest {
        CharacterAssignmentRequest(
            headIDs: targetHeadIDs,
            purpose: .addToExistingAlbum(clusterID: activeClusterID)
        )
    }

    private func splitSelection() {
        let headIDs = targetHeadIDs
        let clusterID = activeClusterID
        Task {
            if await store.splitUnresolvedCluster(
                clusterID,
                headIDs: headIDs
            ) {
                finishOrganization(removing: headIDs)
            }
        }
    }

    private func deleteSelection() {
        let headIDs = selectedHeadIDs
        Task {
            if await store.deleteUnresolvedHeads(headIDs) {
                endSelecting()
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
        guard case .removeFromReview = action else {
            assertionFailure("검토 필요 화면에서는 검토 목록 제거만 지원합니다.")
            return false
        }
        return await store.deleteUnresolvedHeads([item.id])
    }

    private func registerCluster(label: String) async -> Bool {
        let headIDs = targetHeadIDs
        let clusterID = activeClusterID
        isRegisteringCharacter = true
        let result = await store.registerUnresolvedCluster(
            clusterID,
            headIDs: headIDs,
            label: label
        )
        isRegisteringCharacter = false
        if result.succeeded {
            finishOrganization(removing: headIDs)
        }
        return result.succeeded
    }

    private func finishOrganization(removing processedHeadIDs: Set<UUID>) {
        guard isSelecting else {
            dismissDetail()
            return
        }

        let remainingHeadIDs = anchorHeadIDs.subtracting(processedHeadIDs)
        guard !remainingHeadIDs.isEmpty else {
            dismissDetail()
            return
        }

        let nextHeadIDs = cluster(mostOverlapping: remainingHeadIDs)
            .map { Set($0.headIDs) }
            ?? remainingHeadIDs
        performWithoutAnimation {
            retainedHeadIDs = nextHeadIDs
        }
        endSelecting()
    }

    private func dismissDetail() {
        // Store refreshes can empty the detail before the initiating task
        // resumes, causing both paths to request dismissal.
        guard !hasRequestedDismissal else { return }
        hasRequestedDismissal = true
        dismiss()
    }

    private func endSelecting() {
        withAnimation(reduceMotion ? nil : .snappy) {
            selectedHeadIDs.removeAll()
            isSelecting = false
        }
    }

    private func cluster(
        mostOverlapping headIDs: Set<UUID>
    ) -> ClusterResult? {
        var bestMatch: (cluster: ClusterResult, overlapCount: Int)?

        for candidate in store.unresolvedClusters {
            let overlapCount = headIDs.intersection(candidate.headIDs).count
            guard overlapCount > 0 else { continue }
            if let bestMatch,
               bestMatch.overlapCount >= overlapCount {
                continue
            }
            bestMatch = (candidate, overlapCount)
        }

        return bestMatch?.cluster
    }
}

func performWithoutAnimation(_ changes: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, changes)
}
