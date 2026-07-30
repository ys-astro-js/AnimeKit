import SwiftUI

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
    @State private var isAddCharacterSheetPresented = false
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
                        isAddCharacterSheetPresented = true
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
            .sheet(isPresented: $isAddCharacterSheetPresented) {
                AddCharacterSheet(
                    store: store,
                    headIDs: request.headIDs
                ) { label in
                    registerCharacter(label: label)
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

    private func registerCharacter(label: String) {
        isAddingCharacter = true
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

struct AddCharacterSheet: View {
    let store: AppStore
    let headIDs: Set<UUID>
    @Environment(\.dismiss) private var dismiss
    let onAdd: (String) -> Void
    @State private var label = ""
    @State private var representativeHead: HeadDetection?
    @FocusState private var isNameFieldFocused: Bool

    private var trimmedLabel: String {
        label.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("캐릭터 이름", text: $label)
                        .focused($isNameFieldFocused)
                        .submitLabel(.done)
                        .onSubmit(addCharacter)
                } header: {
                    representativeImage
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("캐릭터 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if #available(iOS 26.0, *) {
                        Button(role: .cancel) {
                            dismiss()
                        }
                    } else {
                        Button("취소", role: .cancel) {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if #available(iOS 26.0, *) {
                        Button(role: .confirm, action: addCharacter)
                            .disabled(trimmedLabel.isEmpty)
                    } else {
                        Button("추가", action: addCharacter)
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut(.defaultAction)
                            .disabled(trimmedLabel.isEmpty)
                    }
                }
            }
            .onAppear {
                isNameFieldFocused = true
            }
            .task(id: headIDs) {
                representativeHead = try? await store.representativeHead(
                    forCharacterRegistrationHeadIDs: headIDs
                )
            }
        }
        .presentationSizing(.form)
    }

    @ViewBuilder
    private var representativeImage: some View {
        Group {
            if let representativeHead {
                CroppedHeadThumbnailView(
                    photos: store.photos,
                    head: representativeHead
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: 160, height: 160)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
        )
        .accessibilityLabel("캐릭터 대표 이미지")
    }

    private func addCharacter() {
        guard !trimmedLabel.isEmpty else { return }
        onAdd(trimmedLabel)
        dismiss()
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
