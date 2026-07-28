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
    @State private var sortOrder = CharacterListSortOrder.similarity
    @State private var isAddingCharacter = false
    @State private var isAddCharacterAlertPresented = false
    @State private var newCharacterLabel = ""
    @State private var rankings: [CharacterListRanking] = []

    var body: some View {
        NavigationStack {
            List {
                Section("캐릭터") {
                    ForEach(rankings) { ranking in
                        let character = ranking.character
                        Button {
                            assign(to: character.id)
                        } label: {
                            CharacterListRow(
                                store: store,
                                character: character,
                                matchPercentage: ranking.matchPercentage
                            ) {
                                if assigningCharacterID == character.id {
                                    ProgressView()
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                    }
                }
            }
            .navigationTitle("기존 앨범에 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label("닫기", systemImage: "xmark")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newCharacterLabel = ""
                        isAddCharacterAlertPresented = true
                    } label: {
                        Label("캐릭터 추가", systemImage: "plus")
                    }
                    .disabled(isSaving)
                }
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .bottomBar) {
                        Menu {
                            Picker("정렬", selection: $sortOrder) {
                                ForEach(CharacterListSortOrder.allCases) { order in
                                    Text(order.title).tag(order)
                                }
                            }
                        } label: {
                            Label("정렬", systemImage: "arrow.up.arrow.down")
                        }
                    }
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                } else {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Menu {
                            Picker("정렬", selection: $sortOrder) {
                                ForEach(CharacterListSortOrder.allCases) { order in
                                    Text(order.title).tag(order)
                                }
                            }
                        } label: {
                            Label("정렬", systemImage: "arrow.up.arrow.down")
                        }
                        Spacer()
                    }
                }
            }
            .alert(
                "캐릭터 추가",
                isPresented: $isAddCharacterAlertPresented
            ) {
                TextField("캐릭터 이름", text: $newCharacterLabel)
                Button("취소", role: .cancel) {}
                Button("추가") {
                    registerCharacter()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(
                    newCharacterLabel
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .isEmpty
                )
            } message: {
                Text("선택한 사진을 새 캐릭터 앨범에 추가합니다.")
            }
        }
        .task(
            id: CharacterRankingTaskID(
                dataRevision: store.dataRevision,
                sortOrder: sortOrder
            )
        ) {
            await updateRankings()
        }
        .presentationDetents([.medium, .large])
    }

    private var isSaving: Bool {
        assigningCharacterID != nil || isAddingCharacter || store.isBusy
    }

    private func updateRankings() async {
        let nextRankings = await CharacterListSorter.rankings(
            store.characters,
            by: sortOrder,
            referenceHeads: request.headIDs.compactMap { store.headsByID[$0] }
        )
        guard !Task.isCancelled else { return }
        rankings = nextRankings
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

    private func registerCharacter() {
        isAddingCharacter = true
        let label = newCharacterLabel
        Task {
            if await store.registerUnresolvedCluster(
                request.clusterID,
                headIDs: request.headIDs,
                label: label
            ) {
                dismiss()
                onAssigned()
            } else {
                isAddingCharacter = false
            }
        }
    }
}

struct CharacterListRow<Accessory: View>: View {
    let store: AppStore
    let character: CharacterRecord
    let matchPercentage: Int?
    let accessory: Accessory

    private var representative: HeadDetection? {
        store.headsByID[character.representativeHeadID]
    }

    init(
        store: AppStore,
        character: CharacterRecord,
        matchPercentage: Int?,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.store = store
        self.character = character
        self.matchPercentage = matchPercentage
        self.accessory = accessory()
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
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Text(character.label)
                .foregroundStyle(.primary)

            Spacer()

            if let matchPercentage {
                Text("\(matchPercentage)% 일치")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            accessory
        }
        .contentShape(Rectangle())
    }
}
