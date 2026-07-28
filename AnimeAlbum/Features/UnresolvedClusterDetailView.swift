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
    @State private var isAddCharacterAlertPresented = false
    @State private var isDeleteConfirmationPresented = false
    @State private var newCharacterLabel = ""
    @State private var characterPickerRequest: ClusterSelectionRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var dragSelectionState: PhotoGridDragSelectionState<UUID>?
    private let gridSpacing: CGFloat = 2
    private let suggestedBarSpacing: CGFloat = 12
    private let photoGridGeometry = FixedColumnPhotoGridGeometry(
        columnCount: 3,
        spacing: 2
    )

    private var members: [HeadDetection] {
        cluster.headIDs.compactMap { store.headsByID[$0] }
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
        guard let characterID = cluster.characterMatch?.characterID else {
            return nil
        }
        return store.characters.first { $0.id == characterID }
    }

    private var visibleSuggestedCharacter: CharacterRecord? {
        isSelecting ? nil : suggestedCharacter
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
        .navigationTitle("")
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

            if #available(iOS 26.0, *) {
                if isSelecting {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .close) {
                            toggleSelecting()
                        }
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        beginSelectionButton
                    }
                }
            } else {
                ToolbarItem(
                    placement: .topBarTrailing
                ) {
                    selectionModeButton
                }
            }

            if isSelecting {
                if #available(iOS 26.0, *) {
                    ToolbarItemGroup(placement: .bottomBar) {
                        addCharacterButton
                        moveButton
                        splitButton
                    }

                    ToolbarSpacer(.flexible, placement: .bottomBar)

                    ToolbarItem(
                        id: "delete-selected-heads",
                        placement: .bottomBar
                    ) {
                        deleteSelectionButton
                    }
                } else {
                    ToolbarItemGroup(placement: .bottomBar) {
                        addCharacterButton
                        moveButton
                        splitButton
                        Spacer()
                        deleteSelectionButton
                    }
                }
            } else if #available(iOS 26.0, *) {
                ToolbarItemGroup(placement: .bottomBar) {
                    addCharacterButton
                    moveButton
                }

                ToolbarSpacer(.flexible, placement: .bottomBar)
            } else {
                ToolbarItemGroup(placement: .bottomBar) {
                    addCharacterButton
                    moveButton
                    Spacer()
                }
            }
        }
        .suggestedCharacterBar(
            isPresented: visibleSuggestedCharacter != nil,
            animation: reduceMotion ? nil : .default
        ) {
            if let suggestedCharacter = visibleSuggestedCharacter {
                suggestedCharacterAccessoryBar(suggestedCharacter)
            }
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                characterPickerRequest = ClusterSelectionRequest(
                    clusterID: cluster.id,
                    headIDs: headIDs
                )
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $characterPickerRequest) { request in
            ExistingCharacterPickerView(
                store: store,
                request: request
            ) {
                dismiss()
            }
        }
        .alert(
            "캐릭터 추가",
            isPresented: $isAddCharacterAlertPresented
        ) {
            TextField("캐릭터 이름", text: $newCharacterLabel)
            Button("취소", role: .cancel) {}
            Button("추가") {
                registerCluster()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(
                newCharacterLabel
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
            )
        }
        .onChange(of: allHeadIDs) { _, availableHeadIDs in
            selectedHeadIDs.formIntersection(availableHeadIDs)
            if availableHeadIDs.isEmpty { dismiss() }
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
    private func suggestedCharacterAccessoryBar(
        _ character: CharacterRecord
    ) -> some View {
        if #available(iOS 26.0, *) {
            HStack(spacing: suggestedBarSpacing) {
                suggestedCharacterInformation(character)

                acceptSuggestedCharacterControl
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
            }
            .padding(6)
            .frame(minHeight: 44)
            .glassEffect(.regular, in: .capsule)
            .glassEffectTransition(.materialize)
        } else {
            HStack(spacing: suggestedBarSpacing) {
                suggestedCharacterInformation(character)

                acceptSuggestedCharacterControl
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
            }
            .padding(6)
            .frame(minHeight: 44)
        }
    }

    private func suggestedCharacterInformation(
        _ character: CharacterRecord
    ) -> some View {
        HStack(spacing: suggestedBarSpacing) {
            suggestedCharacterThumbnail(character)
                .frame(width: 32, height: 32)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: character.label)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("제안됨")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("제안 캐릭터")
        .accessibilityValue(character.label)
    }

    private var acceptSuggestedCharacterControl: some View {
        Button(action: acceptSuggestedCharacter) {
            Label("제안 수락", systemImage: "checkmark")
                .labelStyle(.iconOnly)
        }
        .disabled(store.isBusy)
    }

    @ViewBuilder
    private func suggestedCharacterThumbnail(
        _ character: CharacterRecord
    ) -> some View {
        if let representativeHead = store.headsByID[
            character.representativeHeadID
        ] {
            CroppedHeadThumbnailView(
                photos: store.photos,
                head: representativeHead
            )
        } else {
            PhotoThumbnailView(
                photos: store.photos,
                assetIdentifier: character.representativeAssetIdentifier
            )
        }
    }

    private var addCharacterButton: some View {
        Button(action: presentAddCharacterAlert) {
            Label(
                "캐릭터 추가",
                systemImage: "person.badge.plus"
            )
            .labelStyle(.iconOnly)
        }
        .disabled(targetHeadIDs.isEmpty || store.isBusy)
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
            "선택한 검토 필요 캐릭터 삭제",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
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

    private func presentAddCharacterAlert() {
        newCharacterLabel = ""
        isAddCharacterAlertPresented = true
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

    private func selectionRequest() -> ClusterSelectionRequest {
        ClusterSelectionRequest(
            clusterID: cluster.id,
            headIDs: targetHeadIDs
        )
    }

    private func splitSelection() {
        let headIDs = targetHeadIDs
        Task {
            if await store.splitUnresolvedCluster(
                cluster.id,
                headIDs: headIDs
            ) {
                dismiss()
            }
        }
    }

    private func deleteSelection() {
        let headIDs = selectedHeadIDs
        Task {
            if await store.deleteUnresolvedHeads(headIDs) {
                performWithoutAnimation {
                    selectedHeadIDs.removeAll()
                    isSelecting = false
                }
            }
        }
    }

    private func registerCluster() {
        let label = newCharacterLabel
        let headIDs = targetHeadIDs
        Task {
            if await store.registerUnresolvedCluster(
                cluster.id,
                headIDs: headIDs,
                label: label
            ) {
                dismiss()
            }
        }
    }

    private func acceptSuggestedCharacter() {
        guard let characterID = suggestedCharacter?.id else { return }
        let headIDs = allHeadIDs
        Task {
            if await store.assignUnresolvedCluster(
                cluster.id,
                headIDs: headIDs,
                to: characterID
            ) {
                dismiss()
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func suggestedCharacterBar<BarContent: View>(
        isPresented: Bool,
        animation: Animation?,
        @ViewBuilder barContent: () -> BarContent
    ) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaInset(edge: .bottom, spacing: 0) {
                GlassEffectContainer(spacing: 0) {
                    if isPresented {
                        barContent()
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                    }
                }
            }
            .animation(animation, value: isPresented)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                if isPresented {
                    barContent()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                        .background(.bar)
                }
            }
            .animation(animation, value: isPresented)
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
