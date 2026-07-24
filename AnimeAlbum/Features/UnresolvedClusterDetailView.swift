import SwiftUI
import UIKit

struct UnresolvedClusterDetailView: View {
    private static let registrationControlHeight: CGFloat = 50

    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    let cluster: ClusterResult
    @Binding var isBottomToolbarPresented: Bool
    @State private var selectedHeadIDs: Set<UUID> = []
    @State private var isSelecting = false
    @State private var label = ""
    @State private var characterPickerRequest: ClusterSelectionRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var isDeleteConfirmationPresented = false
    @State private var selectionFrames: [UUID: CGRect] = [:]
    @State private var dragSelectionState: PhotoGridDragSelectionState?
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
        .navigationTitle("미등록 캐릭터")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                selectionModeButton
            }

            if isSelecting {
                if #available(iOS 26.0, *) {
                    ToolbarItemGroup(placement: .bottomBar) {
                        moveSelectionButton
                        splitSelectionButton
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
                        moveSelectionButton
                        splitSelectionButton
                        Spacer()
                        deleteSelectionButton
                    }
                }
            }
        }
        .toolbarVisibility(isSelecting ? .hidden : .automatic, for: .tabBar)
        .onChange(of: isSelecting, initial: true) { _, isSelecting in
            isBottomToolbarPresented = isSelecting
        }
        .onDisappear {
            isBottomToolbarPresented = false
        }
        .unresolvedRegistrationBar(isPresented: !isSelecting) {
            registrationEditor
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
        .onChange(of: allHeadIDs) { _, availableHeadIDs in
            selectedHeadIDs.formIntersection(availableHeadIDs)
            if availableHeadIDs.isEmpty { dismiss() }
        }
        .onChange(of: isSelecting) { _, _ in
            dragSelectionState = nil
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
        }
    }

    private var moveSelectionButton: some View {
        Button {
            presentCharacterPicker()
        } label: {
            Label("이동", systemImage: "folder.badge.plus")
        }
        .disabled(
            selectedHeadIDs.isEmpty
                || store.characters.isEmpty
                || store.isBusy
        )
    }

    private var splitSelectionButton: some View {
        Button {
            splitSelection()
        } label: {
            Label("분리", systemImage: "rectangle.split.2x1")
        }
        .disabled(
            selectedHeadIDs.isEmpty
                || selectedHeadIDs == allHeadIDs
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
            "선택 항목 삭제",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                deleteSelection()
            }
            Button("취소", role: .cancel) {}
        }
    }

    private func toggleSelecting() {
        performWithoutAnimation {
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
            headIDs: selectedHeadIDs
        )
    }

    private func splitSelection() {
        let headIDs = selectedHeadIDs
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
                dismiss()
            }
        }
    }

    @ViewBuilder
    private var registrationEditor: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 12) {
                    registrationTextField
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 18)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: Self.registrationControlHeight,
                            maxHeight: Self.registrationControlHeight
                        )
                        .glassEffect(
                            .regular.interactive(),
                            in: .capsule
                        )

                    registrationButton
                        .buttonStyle(.glassProminent)
                }
                .controlSize(.large)
            }
        } else {
            HStack(spacing: 8) {
                registrationTextField
                    .textFieldStyle(.roundedBorder)
                    .frame(height: Self.registrationControlHeight)

                registrationButton
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
    }

    private var registrationTextField: some View {
        TextField("캐릭터 이름", text: $label)
            .submitLabel(.done)
            .onSubmit {
                if !isRegistrationDisabled {
                    registerCluster()
                }
            }
    }

    private var registrationButton: some View {
        Button {
            registerCluster()
        } label: {
            Image(systemName: "checkmark")
                .font(.body.weight(.semibold))
        }
        .buttonBorderShape(.circle)
        .disabled(isRegistrationDisabled)
        .accessibilityLabel("등록")
    }

    private var isRegistrationDisabled: Bool {
        label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || store.isBusy
    }

    private func registerCluster() {
        let label = label
        let headIDs = allHeadIDs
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

private extension View {
    @ViewBuilder
    func unresolvedRegistrationBar<BarContent: View>(
        isPresented: Bool,
        @ViewBuilder content: () -> BarContent
    ) -> some View {
        safeAreaInset(edge: .bottom, spacing: 8) {
            if isPresented {
                content()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }
}

func performWithoutAnimation(_ changes: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, changes)
}
