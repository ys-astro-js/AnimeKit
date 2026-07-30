import SwiftUI
import UIKit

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
    @State private var retainedHeadIDs: Set<UUID>?
    @State private var isRegisteringCharacter = false
    @State private var hasRequestedDismissal = false
    private let gridSpacing: CGFloat = 2
    private let photoGridGeometry = FixedColumnPhotoGridGeometry(
        columnCount: 3,
        spacing: 2
    )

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
        let headIDs = activeCluster?.headIDs
            ?? cluster.headIDs.filter(anchorHeadIDs.contains)
        return headIDs.compactMap { headID in
            guard let head = store.headsByID[headID],
                  head.characterID == nil else {
                return nil
            }
            return head
        }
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
            let preheatTargets = photoGridPreheatTargets(
                width: proxy.size.width,
                displayScale: displayScale
            )
            ScrollView {
                LazyVGrid(
                    columns: photoGridGeometry.columns,
                    spacing: gridSpacing
                ) {
                    ForEach(members) { head in
                        let isSelected = selectedHeadIDs.contains(head.id)
                        UnresolvedHeadThumbnailButton(
                            photos: store.photos,
                            head: head,
                            isSelecting: isSelecting,
                            isSelected: isSelected,
                            onToggleSelection: { toggleHeadSelection(head.id) },
                            onOpen: { image in openPhoto(head, initialImage: image) }
                        )
                    }
                }
                .scrollTargetLayout()
                .background {
                    HorizontalPhotoSelectionInteraction(
                        isEnabled: isSelecting,
                        canBegin: { headIndex(at: $0) != nil },
                        onBegan: updateDragSelection,
                        onChanged: updateDragSelection,
                        onEnded: { dragSelectionState = nil }
                    )
                }
                .padding(.vertical, gridSpacing)
            }
            .preheatPhotoThumbnails(
                targets: preheatTargets,
                photos: store.photos
            )
        }
        .scrollDismissesKeyboard(.interactively)
        .activeTopScrollEdgeEffect()
        .suggestedCharacterNavigationTitle(suggestedCharacter?.label)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            if isSelecting {
                ToolbarItem(
                    placement: .topBarLeading
                ) {
                    toggleAllSelectionButton
                }
            }

            if isSelecting {
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .close) {
                            toggleSelecting()
                        }
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        selectionModeButton
                    }
                }
            } else {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if suggestedCharacter != nil {
                        acceptSuggestedCharacterButton
                    }

                    beginSelectionButton
                }
            }

            if #available(iOS 26.0, *) {
                ToolbarItemGroup(placement: .bottomBar) {
                    addCharacterButton
                    moveButton

                    if isSelecting {
                        splitButton
                    }
                }

                ToolbarSpacer(.flexible, placement: .bottomBar)

                if isSelecting {
                    ToolbarItem(
                        id: "delete-selected-heads",
                        placement: .bottomBar
                    ) {
                        deleteSelectionButton
                    }
                }
            } else {
                ToolbarItemGroup(placement: .bottomBar) {
                    addCharacterButton
                    moveButton

                    if isSelecting {
                        splitButton
                    }

                    Spacer()

                    if isSelecting {
                        deleteSelectionButton
                    }
                }
            }
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest,
                actionSheet: { headIDs in
                    let request = CharacterAssignmentRequest(
                        headIDs: headIDs,
                        purpose: .addToExistingAlbum(clusterID: activeClusterID)
                    )
                    CharacterAssignmentSheet(
                        store: store,
                        request: request
                    ) {
                        finishOrganization(removing: request.headIDs)
                    }
                }
            )
            .frame(width: 0, height: 0)
        }
        .sheet(item: $characterPickerRequest) { request in
            CharacterAssignmentSheet(
                store: store,
                request: request
            ) {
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

    private var toggleAllSelectionButton: some View {
        Button(areAllHeadsSelected ? "전체 해제" : "전체 선택") {
            toggleAllSelection()
        }
        .disabled(allHeadIDs.isEmpty || store.isBusy)
    }

    @ViewBuilder
    private var addCharacterButton: some View {
        if isAcceptSuggestedCharacterButtonPresented {
            addCharacterControl
        } else {
            addCharacterControl
                .buttonStyle(.borderedProminent)
        }
    }

    private var addCharacterControl: some View {
        Button(action: presentAddCharacterSheet) {
            Label(
                "새로운 캐릭터",
                systemImage: "person.badge.plus"
            )
            .labelStyle(.iconOnly)
        }
        .disabled(targetHeadIDs.isEmpty || store.isBusy)
    }

    private var isAcceptSuggestedCharacterButtonPresented: Bool {
        !isSelecting && suggestedCharacter != nil
    }

    private var moveButton: some View {
        Button(action: presentCharacterPicker) {
            Label("이동", systemImage: "folder")
                .labelStyle(.iconOnly)
        }
        .disabled(
            targetHeadIDs.isEmpty
                || store.characters.isEmpty
                || store.isBusy
        )
    }

    private var splitButton: some View {
        Button(action: splitSelection) {
            Label("분할", systemImage: "arrow.trianglehead.branch")
                .labelStyle(.iconOnly)
        }
        .disabled(
            selectedHeadIDs.isEmpty
                || allHeadIDs.count < 2
                || store.isBusy
        )
    }

    private var deleteSelectionButton: some View {
        Button(role: .destructive) {
            isDeleteConfirmationPresented = true
        } label: {
            Label("삭제", systemImage: "trash")
        }
        .disabled(selectedHeadIDs.isEmpty || store.isBusy)
        .confirmationDialog(
            "선택한 항목을 검토 목록에서 제거할까요?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("제거", role: .destructive) {
                deleteSelection()
            }
            Button("취소", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var selectionModeButton: some View {
        if isSelecting {
            Button {
                toggleSelecting()
            } label: {
                Label("선택 종료", systemImage: "xmark")
            }
        } else {
            beginSelectionButton
        }
    }

    private var beginSelectionButton: some View {
        Button("선택") {
            toggleSelecting()
        }
        .disabled(allHeadIDs.isEmpty || store.isBusy)
    }

    private var acceptSuggestedCharacterButton: some View {
        acceptSuggestedCharacterControl
            .buttonStyle(.borderedProminent)
    }

    private var acceptSuggestedCharacterControl: some View {
        Button(action: acceptSuggestedCharacter) {
            Label(
                "제안 수락",
                systemImage: "person.badge.checkmark"
            )
            .labelStyle(.iconOnly)
        }
        .disabled(store.isBusy)
    }

    private func toggleSelecting() {
        withAnimation(reduceMotion ? nil : .snappy) {
            isSelecting.toggle()
            selectedHeadIDs.removeAll()
        }
    }

    private func updateDragSelection(
        at location: PhotoGridSelectionLocation
    ) {
        guard isSelecting,
              let currentIndex = headIndex(at: location),
              let update = PhotoGridDragSelectionState<UUID>.update(
                existing: dragSelectionState,
                currentIndex: currentIndex,
                itemIDs: members.map(\.id),
                selection: selectedHeadIDs
              ) else {
            return
        }
        dragSelectionState = update.state
        guard update.selection != selectedHeadIDs else { return }
        performWithoutAnimation {
            selectedHeadIDs = update.selection
        }
    }

    private func headIndex(
        at location: PhotoGridSelectionLocation
    ) -> Int? {
        photoGridGeometry.itemIndex(
            at: location,
            itemCount: members.count
        )
    }

    private func photoGridPreheatTargets(
        width: CGFloat,
        displayScale: CGFloat
    ) -> [PhotoThumbnailPreheatTarget<UUID>] {
        return members.compactMap { head in
            PhotoThumbnailPreheatTarget.square(
                id: head.id,
                assetIdentifier: head.assetIdentifier,
                crop: head.box,
                geometry: photoGridGeometry,
                containerWidth: width,
                displayScale: displayScale
            )
        }
    }

    private func toggleHeadSelection(_ headID: UUID) {
        performWithoutAnimation {
            if selectedHeadIDs.contains(headID) {
                selectedHeadIDs.remove(headID)
            } else {
                selectedHeadIDs.insert(headID)
            }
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
            ) {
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

    private func openPhoto(_ head: HeadDetection, initialImage: UIImage?) {
        photoBrowserRequest = PhotoBrowserRequest(
            items: photoBrowserItems,
            initialItemID: head.id,
            initialImage: initialImage
        )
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

    private func registerCluster(label: String) async -> Bool {
        let headIDs = targetHeadIDs
        let clusterID = activeClusterID
        isRegisteringCharacter = true
        let didRegister = await store.registerUnresolvedCluster(
            clusterID,
            headIDs: headIDs,
            label: label
        )
        isRegisteringCharacter = false
        if didRegister {
            finishOrganization(removing: headIDs)
        }
        return didRegister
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

private extension View {
    @ViewBuilder
    func suggestedCharacterNavigationTitle(
        _ suggestedCharacterName: String?
    ) -> some View {
        if #available(iOS 26.0, *) {
            navigationTitle(suggestedCharacterName ?? "")
                .navigationSubtitle(
                    suggestedCharacterName == nil ? "" : "제안됨"
                )
        } else {
            navigationTitle(suggestedCharacterName ?? "")
        }
    }

    @ViewBuilder
    func activeTopScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.automatic, for: .top)
                .scrollEdgeEffectHidden(false, for: .top)
        } else {
            self
        }
    }
}

func performWithoutAnimation(_ changes: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, changes)
}
