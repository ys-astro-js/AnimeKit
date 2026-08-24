import SwiftUI

struct AddCharacterSheet: View {
    let store: AppStore
    let headIDs: Set<UUID>
    @Environment(\.dismiss) private var dismiss
    let onAdd: (String) async -> Bool

    var body: some View {
        NavigationStack {
            AddCharacterForm(
                store: store,
                headIDs: headIDs,
                showsCancellationAction: true,
                onAdd: onAdd,
                onSuccess: {
                    dismiss()
                }
            )
        }
        .presentationSizing(.form)
    }
}

struct AddCharacterForm: View {
    let store: AppStore
    let headIDs: Set<UUID>
    let showsCancellationAction: Bool
    let onAdd: (String) async -> Bool
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var label = ""
    @State private var representativeHead: HeadDetection?
    @State private var isLoadingRepresentativeHead = true
    @State private var isSaving = false
    @FocusState private var isNameFieldFocused: Bool

    private var trimmedLabel: String {
        label.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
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
        .disabled(isSaving)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("새로운 캐릭터")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCancellationAction {
                ToolbarItem(placement: .cancellationAction) {
                    if #available(iOS 26.0, *) {
                        Button(role: .cancel) {
                            cancel()
                        }
                        .disabled(isSaving)
                    } else {
                        Button("취소", role: .cancel) {
                            cancel()
                        }
                        .disabled(isSaving)
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if #available(iOS 26.0, *) {
                    Button(role: .confirm, action: addCharacter)
                        .disabled(trimmedLabel.isEmpty || isSaving)
                } else {
                    Button("추가", action: addCharacter)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(trimmedLabel.isEmpty || isSaving)
                }
            }
        }
        .onAppear {
            isNameFieldFocused = true
        }
        .task(id: headIDs) {
            representativeHead = nil
            isLoadingRepresentativeHead = true
            do {
                let loadedHead = try await store.representativeHead(
                    forCharacterRegistrationHeadIDs: headIDs
                )
                guard !Task.isCancelled else { return }
                representativeHead = loadedHead
            } catch {
                store.errorMessage = error.localizedDescription
            }
            guard !Task.isCancelled else { return }
            isLoadingRepresentativeHead = false
        }
        .interactiveDismissDisabled(isSaving)
    }

    @ViewBuilder
    private var representativeImage: some View {
        Group {
            if let representativeHead {
                CroppedHeadThumbnailView(
                    photos: store.photos,
                    head: representativeHead
                )
            } else if isLoadingRepresentativeHead {
                LoadingSkeleton(cornerRadius: 16)
            } else {
                CharacterImagePlaceholder()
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
        guard !trimmedLabel.isEmpty, !isSaving else { return }
        let label = trimmedLabel
        isNameFieldFocused = false
        isSaving = true
        Task {
            if await onAdd(label) {
                onSuccess()
            } else {
                isSaving = false
            }
        }
    }

    private func cancel() {
        isNameFieldFocused = false
        Task { @MainActor in
            await Task.yield()
            dismiss()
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
