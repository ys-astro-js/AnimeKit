import SwiftUI
import UIKit

struct UnresolvedClusterDetailView: View {
    private static let suggestionSideClearance: CGFloat = 56

    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let cluster: ClusterResult
    @Binding var isBottomToolbarPresented: Bool
    @State private var selectedHeadIDs: Set<UUID> = []
    @State private var isSelecting = false
    @State private var isAddCharacterAlertPresented = false
    @State private var isDeleteConfirmationPresented = false
    @State private var newCharacterLabel = ""
    @State private var characterPickerRequest: ClusterSelectionRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var selectionFrames: [UUID: CGRect] = [:]
    @State private var dragSelectionState: PhotoGridDragSelectionState?
    @State private var isSuggestionPillPresented = false
    @State private var hasPreparedSuggestionPresentation = false
    private let gridSpacing: CGFloat = 2

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: gridSpacing),
            count: 3
        )
    }

    private var members: [HeadDetection] {
        cluster.headIDs.compactMap { store.headsByID[$0] }
    }

    private var allHeadIDs: Set<UUID> {
        Set(members.map(\.id))
    }

    private var effectiveHeadIDs: Set<UUID> {
        selectedHeadIDs.isEmpty ? allHeadIDs : selectedHeadIDs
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

    private var photoBrowserItems: [PhotoBrowserItem] {
        members.map { head in
            PhotoBrowserItem(
                id: head.id,
                assetIdentifier: head.assetIdentifier,
                title: "미등록",
                actionIDs: [head.id],
                annotationHeads: [head],
                transitionCropRect: head.box.cgRect
            )
        }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: gridSpacing) {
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
                    .background {
                        if isSelecting {
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: PhotoGridSelectionFramePreferenceKey.self,
                                    value: [
                                        head.id: proxy.frame(
                                            in: .global
                                        )
                                    ]
                                )
                            }
                        }
                    }
                }
            }
            .padding(.vertical, gridSpacing)
            .onPreferenceChange(PhotoGridSelectionFramePreferenceKey.self) {
                guard selectionFrames != $0 else { return }
                selectionFrames = $0
            }
            .background {
                HorizontalPhotoSelectionInteraction(
                    isEnabled: isSelecting,
                    canBegin: { headIndex(at: $0) != nil },
                    onBegan: updateDragSelection,
                    onChanged: updateDragSelection,
                    onEnded: { dragSelectionState = nil }
                )
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .activeTopScrollEdgeEffect()
        .navigationTitle("미등록 캐릭터")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let suggestedCharacter {
                HStack(spacing: 0) {
                    Spacer(minLength: Self.suggestionSideClearance)

                    CharacterNameSuggestionPill(
                        store: store,
                        character: suggestedCharacter,
                        isDisabled: store.isBusy,
                        isPresented: isSuggestionPillPresented,
                        onAccept: acceptSuggestedCharacter
                    )

                    Spacer(minLength: Self.suggestionSideClearance)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        }
        .task {
            await presentInitialSuggestionPill()
        }
        .onChange(of: suggestedCharacter?.id) {
            guard hasPreparedSuggestionPresentation else { return }
            setSuggestionPillPresented($1 != nil && !isSelecting)
        }
        .toolbar {
            if isSelecting {
                ToolbarItem(
                    id: "toggle-all-selection",
                    placement: .topBarLeading
                ) {
                    toggleAllSelectionButton
                }
            }

            ToolbarItem(
                id: "selection-mode",
                placement: .topBarTrailing
            ) {
                selectionModeButton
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
            }
        }
        .toolbarVisibility(isSelecting ? .hidden : .automatic, for: .tabBar)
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
        .onChange(of: isSelecting, initial: true) { _, isSelecting in
            dragSelectionState = nil
            isBottomToolbarPresented = isSelecting

            guard hasPreparedSuggestionPresentation else { return }
            setSuggestionPillPresented(
                !isSelecting && suggestedCharacter != nil
            )
        }
        .onDisappear {
            isBottomToolbarPresented = false
        }
    }

    @MainActor
    private func presentInitialSuggestionPill() async {
        await Task.yield()
        guard !Task.isCancelled else { return }
        hasPreparedSuggestionPresentation = true
        setSuggestionPillPresented(suggestedCharacter != nil)
    }

    @MainActor
    private func setSuggestionPillPresented(_ isPresented: Bool) {
        guard isSuggestionPillPresented != isPresented else { return }

        if reduceMotion {
            isSuggestionPillPresented = isPresented
        } else {
            withAnimation {
                isSuggestionPillPresented = isPresented
            }
        }
    }

    private var toggleAllSelectionButton: some View {
        Button(areAllHeadsSelected ? "전체 해제" : "전체 선택") {
            toggleAllSelection()
        }
        .disabled(allHeadIDs.isEmpty || store.isBusy)
    }

    private var addCharacterButton: some View {
        Button(action: presentAddCharacterAlert) {
            Label(
                "캐릭터 추가",
                systemImage: "person.badge.plus"
            )
            .labelStyle(.iconOnly)
        }
        .disabled(selectedHeadIDs.isEmpty || store.isBusy)
    }

    private var moveButton: some View {
        Button(action: presentCharacterPicker) {
            Label("이동", systemImage: "folder")
                .labelStyle(.iconOnly)
        }
        .disabled(
            selectedHeadIDs.isEmpty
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
            "선택한 미등록 캐릭터 삭제",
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
            if #available(iOS 26.0, *) {
                Button(role: .close) {
                    toggleSelecting()
                } label: {
                    Label("선택 종료", systemImage: "xmark")
                }
            } else {
                Button {
                    toggleSelecting()
                } label: {
                    Label("선택 종료", systemImage: "xmark")
                }
            }
        } else {
            Button("선택") {
                toggleSelecting()
            }
            .disabled(allHeadIDs.isEmpty || store.isBusy)
        }
    }

    private func toggleSelecting() {
        withAnimation(reduceMotion ? nil : .snappy) {
            isSelecting.toggle()
            selectedHeadIDs.removeAll()
        }
    }

    private func updateDragSelection(at location: CGPoint) {
        guard isSelecting else { return }

        guard let anchorIndex = dragSelectionState?.anchorIndex
            ?? headIndex(at: location),
              let currentIndex = headIndex(at: location),
              members.indices.contains(anchorIndex) else { return }

        let state = dragSelectionState ?? PhotoGridDragSelectionState(
            anchorIndex: anchorIndex,
            initialSelection: selectedHeadIDs,
            shouldSelect: !selectedHeadIDs.contains(members[anchorIndex].id)
        )
        guard state.currentIndex != currentIndex else { return }

        let lowerBound = min(state.anchorIndex, currentIndex)
        let upperBound = max(state.anchorIndex, currentIndex)
        let activeRange = Set(members[lowerBound...upperBound].map(\.id))
        var selection = state.initialSelection
        if state.shouldSelect {
            selection.formUnion(activeRange)
        } else {
            selection.subtract(activeRange)
        }

        var updatedState = state
        updatedState.currentIndex = currentIndex
        dragSelectionState = updatedState
        guard selection != selectedHeadIDs else { return }
        performWithoutAnimation {
            selectedHeadIDs = selection
        }
    }

    private func headIndex(at location: CGPoint) -> Int? {
        guard let headID = selectionFrames.first(where: { _, frame in
            frame.contains(location)
        })?.key else { return nil }
        return members.firstIndex { $0.id == headID }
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
            headIDs: effectiveHeadIDs
        )
    }

    private func splitSelection() {
        let headIDs = effectiveHeadIDs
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
        let headIDs = effectiveHeadIDs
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

private struct CharacterNameSuggestionPill: View {
    let store: AppStore
    let character: CharacterRecord
    let isDisabled: Bool
    let isPresented: Bool
    let onAccept: () -> Void
    @State private var controlLength: CGFloat = 44

    private var representative: HeadDetection? {
        store.headsByID[character.representativeHeadID]
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            ZStack {
                layoutPlaceholder

                GlassEffectContainer(spacing: 12) {
                    if isPresented {
                        pillContent
                            .glassEffect(.regular, in: .capsule)
                            .glassEffectTransition(.materialize)
                    }
                }
            }
        } else {
            ZStack {
                layoutPlaceholder

                if isPresented {
                    pillContent
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
        }
    }

    private var pillContent: some View {
        content.padding(8)
    }

    private var layoutPlaceholder: some View {
        pillContent
            .hidden()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var content: some View {
        HStack(spacing: 12) {
            representativeImage

            VStack(alignment: .leading, spacing: 0) {
                Text("제안")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(character.label)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .multilineTextAlignment(.leading)
            .frame(
                height: controlLength,
                alignment: .leading
            )

            acceptButton
        }
    }

    @ViewBuilder
    private var representativeImage: some View {
        Group {
            if let representative {
                CroppedHeadThumbnailView(
                    photos: store.photos,
                    head: representative
                )
            } else {
                PhotoThumbnailView(
                    photos: store.photos,
                    assetIdentifier: character.representativeAssetIdentifier
                )
            }
        }
        .frame(
            width: controlLength,
            height: controlLength
        )
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var acceptButton: some View {
        Group {
            if #available(iOS 26.0, *) {
                acceptButtonLabel
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.regular)
            } else {
                acceptButtonLabel
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.regular)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { buttonLength in
            guard buttonLength > 0, controlLength != buttonLength else {
                return
            }
            controlLength = buttonLength
        }
    }

    private var acceptButtonLabel: some View {
        Button(action: onAccept) {
            Label("이름 제안 수락", systemImage: "checkmark")
                .labelStyle(.iconOnly)
        }
        .disabled(isDisabled)
    }
}

private extension View {
    @ViewBuilder
    func activeTopScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectHidden(false, for: .top)
        } else {
            self
        }
    }
}

private struct PhotoGridDragSelectionState {
    let anchorIndex: Int
    let initialSelection: Set<UUID>
    let shouldSelect: Bool
    var currentIndex: Int?
}

private struct PhotoGridSelectionFramePreferenceKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]

    static func reduce(
        value: inout [UUID: CGRect],
        nextValue: () -> [UUID: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, newValue in newValue })
    }
}

func performWithoutAnimation(_ changes: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, changes)
}
