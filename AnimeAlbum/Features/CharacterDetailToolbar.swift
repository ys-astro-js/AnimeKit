import SwiftUI

struct CharacterDetailToolbar: ToolbarContent {
    let isSelecting: Bool
    let areAllAssetsSelected: Bool
    let hasAssets: Bool
    let selectedHeadIDs: Set<UUID>
    let selectedAssetIdentifiers: Set<String>
    let isBusy: Bool
    let assignmentTransitionID: String
    let transitionNamespace: Namespace.ID
    @Binding var isDeletionConfirmationPresented: Bool
    let onToggleAllSelection: () -> Void
    let onToggleSelecting: () -> Void
    let onRename: () -> Void
    let onDeleteCharacter: () -> Void
    let onChangeCharacter: () -> Void
    let onDeleteSelection: (SelectionDeletionAction) -> Void
    private let deletionConfiguration = PhotoBrowserAssetActionConfiguration
        .characterAlbum

    @ToolbarContentBuilder
    var body: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                CharacterToggleAllSelectionButton(
                    areAllAssetsSelected: areAllAssetsSelected,
                    isDisabled: !hasAssets || isBusy,
                    action: onToggleAllSelection
                )
            }
        }

        if #available(iOS 26.0, *) {
            ToolbarSpacer(.flexible, placement: .automatic)

            if !isSelecting {
                ToolbarItem(placement: .automatic) {
                    CharacterAlbumActionsMenu(
                        isBusy: isBusy,
                        onRename: onRename,
                        onDelete: onDeleteCharacter
                    )
                }
                ToolbarSpacer(.fixed, placement: .automatic)
            }

            ToolbarItem(placement: .automatic) {
                if isSelecting {
                    Button(role: .close, action: onToggleSelecting)
                } else {
                    Button("선택", action: onToggleSelecting)
                        .disabled(!hasAssets || isBusy)
                }
            }

            if isSelecting {
                ToolbarItem(
                    id: assignmentTransitionID,
                    placement: .bottomBar
                ) {
                    changeCharacterButton
                }
                .matchedTransitionSource(
                    id: assignmentTransitionID,
                    in: transitionNamespace
                )
                ToolbarSpacer(.flexible, placement: .bottomBar)

                ToolbarItem(
                    id: "delete-selected-assets",
                    placement: .bottomBar
                ) {
                    deleteSelectionButton
                }
            }
        } else {
            if !isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    CharacterAlbumActionsMenu(
                        isBusy: isBusy,
                        onRename: onRename,
                        onDelete: onDeleteCharacter
                    )
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    Button(action: onToggleSelecting) {
                        Label("사진 선택 종료", systemImage: "xmark")
                    }
                } else {
                    Button("선택", action: onToggleSelecting)
                        .disabled(!hasAssets || isBusy)
                }
            }

            if isSelecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    changeCharacterButton
                    Spacer()
                    deleteSelectionButton
                }
            }
        }
    }

    private var changeCharacterButton: some View {
        Button(action: onChangeCharacter) {
            Label("캐릭터 변경", systemImage: "person.2")
        }
        .disabled(selectedHeadIDs.isEmpty || isBusy)
    }

    private var deleteSelectionButton: some View {
        Button(role: .destructive) {
            isDeletionConfirmationPresented = true
        } label: {
            Label("삭제", systemImage: "trash")
        }
        .confirmationDialog(
            deletionConfiguration.deletionTitle,
            isPresented: $isDeletionConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(deletionConfiguration.removeActionTitle) {
                onDeleteSelection(.character)
            }
            .disabled(selectedHeadIDs.isEmpty || isBusy)

            if let deleteActionTitle = deletionConfiguration
                .deleteActionTitle {
                Button(deleteActionTitle, role: .destructive) {
                    onDeleteSelection(.photo)
                }
                .disabled(selectedAssetIdentifiers.isEmpty || isBusy)
            }

            Button("취소", role: .cancel) {}
        }
        .disabled(selectedAssetIdentifiers.isEmpty || isBusy)
    }
}

private struct CharacterAlbumActionsMenu: View {
    let isBusy: Bool
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Menu {
            Button(action: onRename) {
                Label("앨범 이름 변경", systemImage: "pencil")
            }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("앨범 삭제", systemImage: "trash")
            }
        } label: {
            Label("메뉴", systemImage: "ellipsis")
        }
        .disabled(isBusy)
    }
}

private struct CharacterToggleAllSelectionButton: View {
    let areAllAssetsSelected: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(areAllAssetsSelected ? "전체 해제" : "전체 선택", action: action)
            .disabled(isDisabled)
    }
}

enum SelectionDeletionAction {
    case character
    case photo
}
