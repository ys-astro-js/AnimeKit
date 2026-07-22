import SwiftUI
import UIKit

struct ClusterSelectionRequest: Identifiable {
    let id = UUID()
    let clusterID: Int
    let headIDs: Set<UUID>
}

struct ExistingCharacterPickerView: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: ClusterSelectionRequest
    let onAssigned: () -> Void
    @State private var assigningCharacterID: UInt64?

    var body: some View {
        NavigationStack {
            List(store.characters) { character in
                Button {
                    assign(to: character.id)
                } label: {
                    ExistingCharacterRow(
                        store: store,
                        character: character,
                        isAssigning: assigningCharacterID == character.id
                    )
                }
                .buttonStyle(.plain)
                .disabled(assigningCharacterID != nil || store.isBusy)
            }
            .navigationTitle("기존 앨범에 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func assign(to characterID: UInt64) {
        assigningCharacterID = characterID
        Task {
            if await store.assignUnresolvedCluster(
                request.clusterID,
                headIDs: request.headIDs,
                to: characterID
            ) {
                dismiss()
                onAssigned()
            } else {
                assigningCharacterID = nil
            }
        }
    }
}

private struct ExistingCharacterRow: View {
    let store: AppStore
    let character: CharacterRecord
    let isAssigning: Bool

    private var representative: HeadDetection? {
        store.headsByID[character.representativeHeadID]
    }

    var body: some View {
        HStack(spacing: 12) {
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
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(character.label)
                .foregroundStyle(.primary)

            Spacer()

            if isAssigning {
                ProgressView()
            }
        }
        .contentShape(Rectangle())
    }
}

