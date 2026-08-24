import SwiftUI

struct CharacterAssignmentSheet: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: CharacterAssignmentRequest
    var onAssigned: (Set<UUID>) -> Void = { _ in }
    @State private var isSaving = false
    @State private var assigningCharacterID: UInt64?
    @State private var sortOrder = CharacterListSortOrder.similarity
    @State private var isAddCharacterFormPresented = false
    @State private var rankings: [CharacterListRanking] = []

    var body: some View {
        NavigationStack {
            List {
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
                            } else if selectedCharacterID == character.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .disabled(isBusy)
            .navigationTitle(request.purpose.title)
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
                    if showsMarkAsUnregisteredButton {
                        Button {
                            assign(to: nil)
                        } label: {
                            Label(
                                "미등록",
                                systemImage: "person.crop.circle.badge.questionmark"
                            )
                        }
                        .disabled(isBusy)
                    }

                    addCharacterButton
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
            .navigationDestination(isPresented: $isAddCharacterFormPresented) {
                AddCharacterForm(
                    store: store,
                    headIDs: request.headIDs,
                    showsCancellationAction: false,
                    onAdd: { label in
                        await registerCharacter(label: label)
                    },
                    onSuccess: {
                        dismiss()
                    }
                )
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
    private var addCharacterButton: some View {
        if #available(iOS 26.0, *) {
            addCharacterControl
                .buttonStyle(.glassProminent)
        } else {
            addCharacterControl
                .buttonStyle(.borderedProminent)
        }
    }

    private var addCharacterControl: some View {
        Button {
            isAddCharacterFormPresented = true
        } label: {
            Label("새로운 캐릭터", systemImage: "plus")
        }
        .disabled(isBusy)
    }

    private var isBusy: Bool {
        isSaving || store.isBusy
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

    private var showsMarkAsUnregisteredButton: Bool {
        request.purpose.canMarkAsUnregistered
            && selectedHeads.contains { $0.characterID != nil }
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
        assigningCharacterID = characterID
        Task {
            let result: HeadAssignmentMutationResult
            switch request.purpose {
            case let .addToExistingAlbum(clusterID):
                guard let characterID else {
                    isSaving = false
                    assigningCharacterID = nil
                    return
                }
                result = await store.assignUnresolvedCluster(
                    clusterID,
                    headIDs: request.headIDs,
                    to: characterID
                )
            case .changeCharacter:
                result = await store.reassignHeads(
                    request.headIDs,
                    to: characterID
                )
            }

            if completeAssignment(result) {
                dismiss()
            }
        }
    }

    private func registerCharacter(label: String) async -> Bool {
        isSaving = true
        let result: HeadAssignmentMutationResult
        switch request.purpose {
        case let .addToExistingAlbum(clusterID):
            result = await store.registerUnresolvedCluster(
                clusterID,
                headIDs: request.headIDs,
                label: label
            )
        case .changeCharacter:
            result = await store.registerCharacter(
                headIDs: request.headIDs,
                label: label
            )
        }

        return completeAssignment(result)
    }

    private func completeAssignment(
        _ result: HeadAssignmentMutationResult
    ) -> Bool {
        switch result {
        case let .changed(changedHeadIDs):
            onAssigned(changedHeadIDs)
            return true
        case .unchanged:
            return true
        case .failed:
            isSaving = false
            assigningCharacterID = nil
            return false
        }
    }
}
