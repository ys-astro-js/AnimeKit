import SwiftUI

struct UnresolvedClusterToolbar: ToolbarContent {
    let isSelecting: Bool
    let areAllHeadsSelected: Bool
    let hasHeads: Bool
    let headCount: Int
    let hasSuggestedCharacter: Bool
    let hasCharacters: Bool
    let targetHeadIDs: Set<UUID>
    let selectedHeadIDs: Set<UUID>
    let isBusy: Bool
    @Binding var isDeleteConfirmationPresented: Bool
    let onToggleAllSelection: () -> Void
    let onToggleSelecting: () -> Void
    let onAcceptSuggestedCharacter: () -> Void
    let onAddCharacter: () -> Void
    let onMove: () -> Void
    let onSplit: () -> Void
    let onDelete: () -> Void
    private let deletionConfiguration = PhotoBrowserAssetActionConfiguration
        .unresolvedReview

    @ToolbarContentBuilder
    var body: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                Button(areAllHeadsSelected ? "전체 해제" : "전체 선택") {
                    onToggleAllSelection()
                }
                .disabled(!hasHeads || isBusy)
            }
        }

        if isSelecting {
            ToolbarItem(placement: .topBarTrailing) {
                if #available(iOS 26.0, *) {
                    Button(role: .close, action: onToggleSelecting)
                } else {
                    Button(action: onToggleSelecting) {
                        Label("선택 종료", systemImage: "xmark")
                    }
                }
            }
        } else {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if hasSuggestedCharacter {
                    acceptSuggestedCharacterButton
                }
                Button("선택", action: onToggleSelecting)
                    .disabled(!hasHeads || isBusy)
            }
        }

        if #available(iOS 26.0, *) {
            ToolbarItemGroup(placement: .bottomBar) {
                addCharacterButton
                moveButton
                if isSelecting { splitButton }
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
                if isSelecting { splitButton }
                Spacer()
                if isSelecting { deleteSelectionButton }
            }
        }
    }

    @ViewBuilder
    private var addCharacterButton: some View {
        if !isSelecting && hasSuggestedCharacter {
            addCharacterControl
        } else {
            addCharacterControl.buttonStyle(.borderedProminent)
        }
    }

    private var addCharacterControl: some View {
        Button(action: onAddCharacter) {
            Label("새로운 캐릭터", systemImage: "person.badge.plus")
                .labelStyle(.iconOnly)
        }
        .disabled(targetHeadIDs.isEmpty || isBusy)
    }

    private var moveButton: some View {
        Button(action: onMove) {
            Label("이동", systemImage: "folder")
                .labelStyle(.iconOnly)
        }
        .disabled(targetHeadIDs.isEmpty || !hasCharacters || isBusy)
    }

    private var splitButton: some View {
        Button(action: onSplit) {
            Label("분할", systemImage: "arrow.trianglehead.branch")
                .labelStyle(.iconOnly)
        }
        .disabled(selectedHeadIDs.isEmpty || headCount < 2 || isBusy)
    }

    private var acceptSuggestedCharacterButton: some View {
        Button(action: onAcceptSuggestedCharacter) {
            Label("제안 수락", systemImage: "person.badge.checkmark")
                .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderedProminent)
        .disabled(isBusy)
    }

    private var deleteSelectionButton: some View {
        Button(role: .destructive) {
            isDeleteConfirmationPresented = true
        } label: {
            Label("삭제", systemImage: "trash")
        }
        .disabled(selectedHeadIDs.isEmpty || isBusy)
        .confirmationDialog(
            deletionConfiguration.deletionTitle,
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(
                deletionConfiguration.removeActionTitle,
                role: .destructive,
                action: onDelete
            )
            Button("취소", role: .cancel) {}
        }
    }
}
