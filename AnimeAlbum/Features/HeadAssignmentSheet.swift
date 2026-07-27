import SwiftUI
import UIKit

struct HeadAssignmentSheet: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: HeadAssignmentRequest
    @State private var isSaving = false
    @State private var sortOrder = CharacterListSortOrder.similarity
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
                            CharacterAssignmentRow(
                                store: store,
                                character: character,
                                matchPercentage: ranking.matchPercentage,
                                isSelected: selectedCharacterID == character.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .disabled(isSaving)
            .navigationTitle("캐릭터 변경")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label("닫기", systemImage: "xmark")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        assign(to: nil)
                    } label: {
                        Label(
                            "검토 필요",
                            systemImage: isUnregisteredSelected
                                ? "checkmark"
                                : "person.crop.circle.badge.questionmark"
                        )
                    }
                    .disabled(isSaving || isUnregisteredSelected)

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
                .disabled(
                    newCharacterLabel
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .isEmpty
                )
            } message: {
                Text("선택한 사진을 새 캐릭터 앨범으로 분류합니다.")
            }
            .overlay {
                if isSaving {
                    savingIndicator
                }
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

    @ViewBuilder
    private var savingIndicator: some View {
        if #available(iOS 26.0, *) {
            ProgressView()
                .padding(20)
                .glassEffect(in: .rect(cornerRadius: 16))
        } else {
            ProgressView()
                .padding(20)
                .background(.background, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var selectedCharacterID: UInt64? {
        let heads = selectedHeads
        guard let first = heads.first?.characterID,
              heads.allSatisfy({ $0.characterID == first }) else {
            return nil
        }
        return first
    }

    private var selectedHeads: [HeadDetection] {
        request.headIDs.compactMap { store.headsByID[$0] }
    }

    private var isUnregisteredSelected: Bool {
        !selectedHeads.isEmpty
            && selectedHeads.allSatisfy { $0.characterID == nil }
    }

    private func updateRankings() async {
        let nextRankings = await CharacterListSorter.rankings(
            store.characters,
            by: sortOrder,
            referenceHeads: selectedHeads
        )
        guard !Task.isCancelled else { return }
        rankings = nextRankings
    }

    private func assign(to characterID: UInt64?) {
        isSaving = true
        Task {
            defer { isSaving = false }
            if await store.reassignHeads(request.headIDs, to: characterID) {
                dismiss()
            }
        }
    }

    private func registerCharacter() {
        isSaving = true
        let label = newCharacterLabel
        Task {
            defer { isSaving = false }
            if await store.registerCharacter(
                headIDs: request.headIDs,
                label: label
            ) {
                dismiss()
            }
        }
    }
}

struct CharacterAssignmentRow: View {
    let store: AppStore
    let character: CharacterRecord
    let matchPercentage: Int?
    let isSelected: Bool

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
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Text(character.label)
            Spacer()
            if let matchPercentage {
                Text("\(matchPercentage)% 일치")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if isSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .contentShape(Rectangle())
    }
}
