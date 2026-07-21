import SwiftUI

struct UnresolvedView: View {
    @ObservedObject var store: AppStore
    @State private var isSelecting = false
    @State private var selectedClusterIDs = Set<Int>()
    @State private var isDeleteConfirmationPresented = false
    @State private var navigationCluster: ClusterResult?
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 4)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(
                    store.unresolvedClusters,
                    id: \.id
                ) { cluster in
                    Button {
                        if isSelecting {
                            toggleSelection(cluster.id)
                        } else {
                            navigationCluster = cluster
                        }
                    } label: {
                        clusterTile(cluster)
                    }
                    .buttonStyle(NoAnimationSelectionButtonStyle())
                    .accessibilityLabel(accessibilityLabel(for: cluster))
                }
            }
            .padding(4)
        }
        .overlay {
            if store.unresolvedClusters.isEmpty {
                if store.isClusteringUnresolved || store.isUpdatingUnresolved {
                    ProgressView()
                } else if !store.unresolvedHeads.isEmpty {
                    ContentUnavailableView(
                        "미등록 캐릭터 처리 실패",
                        systemImage: "exclamationmark.triangle"
                    )
                } else {
                    ContentUnavailableView(
                        "미등록 캐릭터 없음",
                        systemImage: "checkmark.circle"
                    )
                }
            }
        }
        .navigationTitle("미등록 캐릭터")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $navigationCluster) { cluster in
            UnresolvedClusterDetailView(
                store: store,
                cluster: cluster
            )
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isSelecting ? "완료" : "선택") {
                    performWithoutAnimation {
                        isSelecting.toggle()
                        if !isSelecting {
                            selectedClusterIDs.removeAll()
                        }
                    }
                }
                .disabled(store.unresolvedClusters.isEmpty || store.isBusy)
            }

            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    mergeSelection()
                } label: {
                    Label("병합", systemImage: "square.stack.3d.up")
                }
                .disabled(selectedClusterIDs.count < 2 || store.isBusy)
                .opacity(isSelecting ? 1 : 0)
                .allowsHitTesting(isSelecting)
                .accessibilityHidden(!isSelecting)

                Spacer()

                Button(role: .destructive) {
                    isDeleteConfirmationPresented = true
                } label: {
                    Label("삭제", systemImage: "trash")
                }
                .disabled(selectedClusterIDs.isEmpty || store.isBusy)
                .opacity(isSelecting ? 1 : 0)
                .allowsHitTesting(isSelecting)
                .accessibilityHidden(!isSelecting)
            }
        }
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
        .onChange(of: Set(store.unresolvedClusters.map(\.id))) {
            _, availableClusterIDs in
            selectedClusterIDs.formIntersection(availableClusterIDs)
        }
    }

    private func clusterTile(_ cluster: ClusterResult) -> some View {
        UnresolvedClusterTile(
            store: store,
            cluster: cluster
        )
        .overlay {
            SelectionThumbnailOverlay(
                isSelected: isSelecting
                    && selectedClusterIDs.contains(cluster.id)
            )
        }
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }

    private func toggleSelection(_ clusterID: Int) {
        performWithoutAnimation {
            if selectedClusterIDs.contains(clusterID) {
                selectedClusterIDs.remove(clusterID)
            } else {
                selectedClusterIDs.insert(clusterID)
            }
        }
    }

    private func accessibilityLabel(for cluster: ClusterResult) -> String {
        guard isSelecting else { return "미등록 캐릭터 그룹 열기" }
        return selectedClusterIDs.contains(cluster.id)
            ? "캐릭터 선택 해제"
            : "캐릭터 선택"
    }

    private func mergeSelection() {
        let clusterIDs = selectedClusterIDs
        Task {
            if await store.mergeUnresolvedClusters(clusterIDs) {
                performWithoutAnimation {
                    selectedClusterIDs.removeAll()
                    isSelecting = false
                }
            }
        }
    }

    private func deleteSelection() {
        let clusterIDs = selectedClusterIDs
        Task {
            if await store.deleteUnresolvedClusters(clusterIDs) {
                performWithoutAnimation {
                    selectedClusterIDs.removeAll()
                    isSelecting = false
                }
            }
        }
    }
}

private struct UnresolvedClusterTile: View {
    @ObservedObject var store: AppStore
    let cluster: ClusterResult

    private var representative: HeadDetection? {
        store.heads.first { $0.id == cluster.representativeHeadID }
    }

    var body: some View {
        if let representative {
            SquareCroppedHeadThumbnailView(
                photos: store.photos,
                head: representative
            )
        } else {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
        }
    }
}

private struct SquareCroppedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection

    var body: some View {
        GeometryReader { proxy in
            CroppedHeadThumbnailView(
                photos: photos,
                head: head
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
    }
}

private struct SelectionThumbnailOverlay: View {
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 4)
                .fill(.black.opacity(isSelected ? 0.45 : 0))

            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: 28, height: 28)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.blue)
            }
            .padding(6)
            .opacity(isSelected ? 1 : 0)
        }
        .allowsHitTesting(false)
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }
}

private struct NoAnimationSelectionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

private struct UnresolvedClusterDetailView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let cluster: ClusterResult
    @State private var selectedHeadIDs: Set<UUID>
    @State private var label = ""
    @State private var characterPickerRequest: CharacterPickerRequest?
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 4)]

    init(store: AppStore, cluster: ClusterResult) {
        self.store = store
        self.cluster = cluster
        _selectedHeadIDs = State(initialValue: Set(cluster.headIDs))
    }

    private var members: [HeadDetection] {
        let headsByID = Dictionary(
            uniqueKeysWithValues: store.heads.map { ($0.id, $0) }
        )
        return cluster.headIDs.compactMap { headsByID[$0] }
    }

    private var allHeadIDs: Set<UUID> {
        Set(members.map(\.id))
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(members) { head in
                    let isSelected = selectedHeadIDs.contains(head.id)
                    Button {
                        toggleHeadSelection(head.id)
                    } label: {
                        SquareCroppedHeadThumbnailView(
                            photos: store.photos,
                            head: head
                        )
                        .overlay {
                            SelectionThumbnailOverlay(
                                isSelected: isSelected
                            )
                        }
                    }
                    .buttonStyle(NoAnimationSelectionButtonStyle())
                    .transaction { transaction in
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
                    .accessibilityLabel(
                        isSelected ? "캐릭터 선택 해제" : "캐릭터 선택"
                    )
                }
            }
            .padding(4)
        }
        .navigationTitle("미등록 캐릭터")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(
                    selectedHeadIDs == allHeadIDs
                        ? "전체 해제"
                        : "전체 선택"
                ) {
                    performWithoutAnimation {
                        if selectedHeadIDs == allHeadIDs {
                            selectedHeadIDs.removeAll()
                        } else {
                            selectedHeadIDs = allHeadIDs
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Text("\(selectedHeadIDs.count)개 선택")
                        .font(.headline)
                    Spacer()
                    if !store.characters.isEmpty {
                        Button("기존 앨범에 추가") {
                            characterPickerRequest = CharacterPickerRequest(
                                clusterID: cluster.id,
                                headIDs: selectedHeadIDs
                            )
                        }
                        .disabled(selectedHeadIDs.isEmpty || store.isBusy)
                    }
                }

                HStack(spacing: 8) {
                    TextField("캐릭터 이름", text: $label)
                        .textFieldStyle(.roundedBorder)
                    Button("등록") {
                        register()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        selectedHeadIDs.isEmpty
                            || label.trimmingCharacters(
                                in: .whitespacesAndNewlines
                            ).isEmpty
                            || store.isBusy
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial)
            .overlay(alignment: .top) { Divider() }
        }
        .sheet(item: $characterPickerRequest) { request in
            ExistingCharacterPickerView(
                store: store,
                request: request
            ) {
                dismiss()
            }
        }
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

    private func register() {
        let headIDs = selectedHeadIDs
        let label = label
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

private func performWithoutAnimation(_ changes: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, changes)
}

private struct CharacterPickerRequest: Identifiable {
    let id = UUID()
    let clusterID: Int
    let headIDs: Set<UUID>
}

private struct ExistingCharacterPickerView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: CharacterPickerRequest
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
    @ObservedObject var store: AppStore
    let character: CharacterRecord
    let isAssigning: Bool

    private var representative: HeadDetection? {
        store.heads.first { $0.id == character.representativeHeadID }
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
