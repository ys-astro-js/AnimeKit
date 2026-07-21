import SwiftUI

struct UnresolvedView: View {
    let store: AppStore
    @State private var isSelecting = false
    @State private var selectedClusterIDs = Set<Int>()
    @State private var isDeleteConfirmationPresented = false
    @State private var navigationCluster: ClusterResult?
    private let gridSpacing: CGFloat = 2

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 150), spacing: gridSpacing)]
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: gridSpacing) {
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
            .padding(.vertical, gridSpacing)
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
    let store: AppStore
    let cluster: ClusterResult

    private var representative: HeadDetection? {
        store.headsByID[cluster.representativeHeadID]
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
    var transitionSourceID: UUID? = nil
    var onSourceImageLoaded: ((UIImage) -> Void)? = nil
    @State private var transitionThumbnail: UIImage?

    var body: some View {
        GeometryReader { proxy in
            CroppedHeadThumbnailView(
                photos: photos,
                head: head,
                onSourceImageLoaded: onSourceImageLoaded,
                onCroppedImageLoaded: { transitionThumbnail = $0 }
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay {
            if let transitionSourceID {
                PhotoBrowserThumbnailSource(
                    id: transitionSourceID,
                    image: transitionThumbnail,
                    cornerRadius: 4
                )
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
    }
}

private struct UnresolvedHeadThumbnailButton: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    let isSelecting: Bool
    let isSelected: Bool
    let onToggleSelection: () -> Void
    let onOpen: (UIImage?) -> Void
    @State private var sourceImage: UIImage?

    var body: some View {
        Button(action: performAction) {
            SquareCroppedHeadThumbnailView(
                photos: photos,
                head: head,
                transitionSourceID: head.id,
                onSourceImageLoaded: { sourceImage = $0 }
            )
            .overlay {
                SelectionThumbnailOverlay(isSelected: isSelecting && isSelected)
            }
        }
        .buttonStyle(NoAnimationSelectionButtonStyle())
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        guard isSelecting else { return "미등록 캐릭터 사진 보기" }
        return isSelected ? "캐릭터 선택 해제" : "캐릭터 선택"
    }

    private func performAction() {
        if isSelecting {
            onToggleSelection()
        } else {
            onOpen(sourceImage)
        }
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
    private static let registrationControlHeight: CGFloat = 50

    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    let cluster: ClusterResult
    @State private var selectedHeadIDs: Set<UUID>
    @State private var isSelecting = false
    @State private var label = ""
    @State private var characterPickerRequest: ClusterSelectionRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var isDeleteConfirmationPresented = false
    private let members: [HeadDetection]
    private let gridSpacing: CGFloat = 2

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 150), spacing: gridSpacing)]
    }

    init(store: AppStore, cluster: ClusterResult) {
        self.store = store
        self.cluster = cluster
        members = cluster.headIDs.compactMap { store.headsByID[$0] }
        _selectedHeadIDs = State(initialValue: [])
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
                }
            }
            .padding(.vertical, gridSpacing)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("미등록 캐릭터")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isSelecting ? "해제" : "선택") {
                    performWithoutAnimation {
                        isSelecting.toggle()
                        selectedHeadIDs.removeAll()
                    }
                }
            }

            if isSelecting {
                ToolbarItemGroup(placement: .bottomBar) {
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

                    Spacer()

                    Button(role: .destructive) {
                        isDeleteConfirmationPresented = true
                    } label: {
                        Label("삭제", systemImage: "trash")
                    }
                    .disabled(selectedHeadIDs.isEmpty || store.isBusy)
                }
            }
        }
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

private func performWithoutAnimation(_ changes: () -> Void) {
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction, changes)
}

private struct ClusterSelectionRequest: Identifiable {
    let id = UUID()
    let clusterID: Int
    let headIDs: Set<UUID>
}

private struct ExistingCharacterPickerView: View {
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
