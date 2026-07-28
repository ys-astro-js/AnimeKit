import SwiftUI
import UIKit

struct CharacterDetailView: View {
    let store: AppStore
    let character: CharacterRecord
    @Binding var isBottomToolbarPresented: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: HeadAssignmentRequest?
    @State private var isHeroMetadataVisible = true
    @State private var isSelecting = false
    @State private var selectedAssetIdentifiers = Set<String>()
    @State private var isRenameAlertPresented = false
    @State private var isCharacterDeleteConfirmationPresented = false
    @State private var selectionDeletionConfirmation: SelectionDeletionAction?
    @State private var proposedAlbumName = ""
    @State private var dragSelectionState: PhotoGridDragSelectionState<String>?
    @State private var usesToolbarAssignmentTransition = false
    @State private var stableHeroHeight: CGFloat?
    @State private var heroLayoutWidth: CGFloat?
    @Namespace private var toolbarTransitionNamespace
    private let gridSpacing: CGFloat = 2
    private let photoGridGeometry = FixedColumnPhotoGridGeometry(
        columnCount: 3,
        spacing: 2
    )
    private let assignmentTransitionID = "character-assignment"

    private var currentCharacter: CharacterRecord {
        store.characters.first(where: { $0.id == character.id }) ?? character
    }

    private var memberAssets: [CharacterAlbumAsset] {
        store.assetsByCharacterID[character.id, default: []]
    }

    private var photoBrowserItems: [PhotoBrowserItem] {
        memberAssets.map { asset in
            PhotoBrowserItem(
                id: asset.sourceHeadID,
                assetIdentifier: asset.assetIdentifier,
                title: currentCharacter.label,
                actionIDs: Set(asset.heads.map(\.id)),
                annotationHeads: asset.heads,
                transitionCropRect: nil
            )
        }
    }

    private var heroAssetIdentifiers: [String] {
        let identifiers = memberAssets.map(\.assetIdentifier)
        return identifiers.isEmpty
            ? [currentCharacter.representativeAssetIdentifier]
            : identifiers
    }

    private var allAssetIdentifiers: Set<String> {
        Set(memberAssets.map(\.assetIdentifier))
    }

    private var areAllAssetsSelected: Bool {
        !allAssetIdentifiers.isEmpty
            && selectedAssetIdentifiers == allAssetIdentifiers
    }

    private var selectedHeadIDs: Set<UUID> {
        Set(
            memberAssets
                .filter { selectedAssetIdentifiers.contains($0.assetIdentifier) }
                .flatMap(\.heads)
                .map(\.id)
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let proposedHeroHeight = max(proxy.size.height / 2, 1)
            let heroHeight = stableHeroHeight ?? proposedHeroHeight
            let preheatTargets = photoGridPreheatTargets(
                width: proxy.size.width,
                displayScale: displayScale
            )

            ScrollView {
                LazyVStack(spacing: gridSpacing) {
                    CharacterHeroSlideshow(
                        photos: store.photos,
                        assetIdentifiers: heroAssetIdentifiers,
                        characterName: currentCharacter.label,
                        imageCount: memberAssets.count,
                        onMetadataVisibilityChange: {
                            updateNavigationTitleVisibility(
                                isHeroMetadataVisible: $0
                            )
                        }
                    )
                    .frame(
                        width: proxy.size.width,
                        height: heroHeight
                    )

                    if memberAssets.isEmpty {
                        ContentUnavailableView(
                            "앨범이 비어 있습니다",
                            systemImage: "photo.stack"
                        )
                        .padding(.top, 80)
                    } else {
                        LazyVGrid(
                            columns: photoGridGeometry.columns,
                            spacing: gridSpacing
                        ) {
                            ForEach(memberAssets) { asset in
                                SquarePhotoTransitionButton(
                                    photos: store.photos,
                                    assetIdentifier: asset.assetIdentifier,
                                    sourceID: asset.sourceHeadID,
                                    accessibilityLabel: "\(currentCharacter.label) 사진 보기",
                                    isSelecting: isSelecting,
                                    isSelected: selectedAssetIdentifiers.contains(
                                        asset.assetIdentifier
                                    ),
                                    onToggleSelection: {
                                        toggleSelection(asset.assetIdentifier)
                                    }
                                ) { image in
                                    photoBrowserRequest = PhotoBrowserRequest(
                                        items: photoBrowserItems,
                                        initialItemID: asset.sourceHeadID,
                                        initialImage: image
                                    )
                                }
                            }
                        }
                        .scrollTargetLayout()
                        .background {
                            HorizontalPhotoSelectionInteraction(
                                isEnabled: isSelecting,
                                canBegin: { assetIndex(at: $0) != nil },
                                onBegan: updateDragSelection,
                                onChanged: updateDragSelection,
                                onEnded: { dragSelectionState = nil }
                            )
                        }
                        .padding(.bottom, gridSpacing)
                    }
                }
            }
            .preheatPhotoThumbnails(
                targets: preheatTargets,
                photos: store.photos
            )
            .activeCharacterTopScrollEdgeEffect()
            .onAppear {
                if stableHeroHeight == nil {
                    stableHeroHeight = proposedHeroHeight
                    heroLayoutWidth = proxy.size.width
                }
            }
            .onChange(of: proxy.size.width) { _, width in
                guard !isSelecting else { return }
                updateHeroLayout(
                    width: width,
                    height: proxy.size.height
                )
            }
            .onChange(of: isSelecting) { _, isSelecting in
                guard !isSelecting else { return }
                updateHeroLayout(
                    width: proxy.size.width,
                    height: proxy.size.height
                )
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(
            isHeroMetadataVisible ? "" : currentCharacter.label
        )
        .navigationSubtitleIfAvailable(
            isHeroMetadataVisible
                ? ""
                : "\(memberAssets.count.formatted())개 항목"
        )
        .toolbarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            if isSelecting {
                ToolbarItem(
                    placement: .topBarLeading
                ) {
                    toggleAllSelectionButton
                }
            }

            if #available(iOS 26.0, *) {
                ToolbarSpacer(.flexible, placement: .automatic)

                if !isSelecting {
                    ToolbarItem(
                        placement: .automatic
                    ) {
                        albumActionsMenu
                    }

                    ToolbarSpacer(.fixed, placement: .automatic)
                }

                if isSelecting {
                    ToolbarItem(placement: .automatic) {
                        Button(role: .close) {
                            toggleSelecting()
                        }
                    }
                } else {
                    ToolbarItem(placement: .automatic) {
                        beginSelectionButton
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
                        in: toolbarTransitionNamespace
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
                    ToolbarItem(
                        placement: .topBarTrailing
                    ) {
                        albumActionsMenu
                    }
                }

                ToolbarItem(
                    placement: .topBarTrailing
                ) {
                    selectionModeButton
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
        .onChange(of: isSelecting, initial: true) { _, isSelecting in
            isBottomToolbarPresented = isSelecting
        }
        .onDisappear {
            isBottomToolbarPresented = false
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                usesToolbarAssignmentTransition = false
                assignmentRequest = HeadAssignmentRequest(headIDs: headIDs)
            }
            .frame(width: 0, height: 0)
        }
        .background {
            NavigationPopGestureControl(isDisabled: isSelecting)
                .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            if #available(iOS 26.0, *), usesToolbarAssignmentTransition {
                HeadAssignmentSheet(store: store, request: request)
                    .navigationTransition(
                        .zoom(
                            sourceID: assignmentTransitionID,
                            in: toolbarTransitionNamespace
                        )
                    )
            } else {
                HeadAssignmentSheet(store: store, request: request)
            }
        }
        .alert("앨범 이름 변경", isPresented: $isRenameAlertPresented) {
            TextField("앨범 이름", text: $proposedAlbumName)
            Button("취소", role: .cancel) {}
            Button("변경") {
                let label = proposedAlbumName
                Task {
                    _ = await store.renameCharacter(character.id, to: label)
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(
                proposedAlbumName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
            )
        } message: {
            Text("사진 앱의 앨범 이름도 함께 변경합니다.")
        }
        .onChange(of: store.characters.contains(where: { $0.id == character.id })) {
            _, isAvailable in
            if !isAvailable { dismiss() }
        }
        .onChange(of: allAssetIdentifiers) { _, availableIdentifiers in
            selectedAssetIdentifiers.formIntersection(availableIdentifiers)
            if availableIdentifiers.isEmpty {
                isSelecting = false
            }
        }
        .onChange(of: isSelecting) { _, _ in
            dragSelectionState = nil
        }
    }

    private func updateDragSelection(
        at location: PhotoGridSelectionLocation
    ) {
        guard isSelecting,
              let currentIndex = assetIndex(at: location),
              let update = PhotoGridDragSelectionState<String>.update(
                existing: dragSelectionState,
                currentIndex: currentIndex,
                itemIDs: memberAssets.map(\.assetIdentifier),
                selection: selectedAssetIdentifiers
              ) else {
            return
        }
        dragSelectionState = update.state
        guard update.selection != selectedAssetIdentifiers else { return }
        performWithoutAnimation {
            selectedAssetIdentifiers = update.selection
        }
    }

    private func assetIndex(
        at location: PhotoGridSelectionLocation
    ) -> Int? {
        photoGridGeometry.itemIndex(
            at: location,
            itemCount: memberAssets.count
        )
    }

    private func photoGridPreheatTargets(
        width: CGFloat,
        displayScale: CGFloat
    ) -> [PhotoThumbnailPreheatTarget<String>] {
        return memberAssets.compactMap { asset in
            PhotoThumbnailPreheatTarget.square(
                id: asset.assetIdentifier,
                assetIdentifier: asset.assetIdentifier,
                geometry: photoGridGeometry,
                containerWidth: width,
                displayScale: displayScale
            )
        }
    }

    private func toggleSelection(_ assetIdentifier: String) {
        if selectedAssetIdentifiers.contains(assetIdentifier) {
            selectedAssetIdentifiers.remove(assetIdentifier)
        } else {
            selectedAssetIdentifiers.insert(assetIdentifier)
        }
    }

    private func toggleAllSelection() {
        if areAllAssetsSelected {
            selectedAssetIdentifiers.removeAll()
        } else {
            selectedAssetIdentifiers = allAssetIdentifiers
        }
    }

    private func endSelecting() {
        isSelecting = false
        selectedAssetIdentifiers.removeAll()
    }

    private func updateHeroLayout(width: CGFloat, height: CGFloat) {
        guard heroLayoutWidth != width else { return }
        performWithoutAnimation {
            heroLayoutWidth = width
            stableHeroHeight = max(height / 2, 1)
        }
    }

    private func updateNavigationTitleVisibility(
        isHeroMetadataVisible: Bool
    ) {
        guard self.isHeroMetadataVisible != isHeroMetadataVisible else {
            return
        }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            self.isHeroMetadataVisible = isHeroMetadataVisible
        }
    }

    private var albumActionsMenu: some View {
        Menu {
            Button {
                proposedAlbumName = currentCharacter.label
                isRenameAlertPresented = true
            } label: {
                Label("앨범 이름 변경", systemImage: "pencil")
            }

            Divider()

            Button(role: .destructive) {
                isCharacterDeleteConfirmationPresented = true
            } label: {
                Label("캐릭터 삭제", systemImage: "trash")
            }
        } label: {
            Label("앨범 더 보기", systemImage: "ellipsis")
        }
        .confirmationDialog(
            "캐릭터와 사진 앱의 앨범을 삭제할까요?",
            isPresented: $isCharacterDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("캐릭터 삭제", role: .destructive) {
                deleteCharacter()
            }
            Button("취소", role: .cancel) {}
        }
        .disabled(store.isBusy)
    }

    private var beginSelectionButton: some View {
        Button("선택") {
            toggleSelecting()
        }
        .disabled(memberAssets.isEmpty || store.isBusy)
    }

    private var toggleAllSelectionButton: some View {
        Button(areAllAssetsSelected ? "전체 해제" : "전체 선택") {
            toggleAllSelection()
        }
        .disabled(memberAssets.isEmpty || store.isBusy)
    }

    @ViewBuilder
    private var selectionModeButton: some View {
        if isSelecting {
            endSelectionButton
        } else {
            beginSelectionButton
        }
    }

    @ViewBuilder
    private var endSelectionButton: some View {
        Button {
            toggleSelecting()
        } label: {
            Label("사진 선택 종료", systemImage: "xmark")
        }
    }

    private func toggleSelecting() {
        withAnimation(reduceMotion ? nil : .snappy) {
            if isSelecting {
                endSelecting()
            } else {
                isSelecting = true
            }
        }
    }

    private var changeCharacterButton: some View {
        Button {
            usesToolbarAssignmentTransition = true
            assignmentRequest = HeadAssignmentRequest(
                headIDs: selectedHeadIDs
            )
        } label: {
            Label("캐릭터 변경", systemImage: "person.2")
        }
        .disabled(selectedHeadIDs.isEmpty || store.isBusy)
    }

    private var deleteSelectionButton: some View {
        Menu {
            Button(role: .destructive) {
                selectionDeletionConfirmation = .character
            } label: {
                Label(
                    "캐릭터 삭제",
                    systemImage: "person.crop.circle.badge.minus"
                )
            }
            .disabled(selectedHeadIDs.isEmpty || store.isBusy)

            Button(role: .destructive) {
                selectionDeletionConfirmation = .photo
            } label: {
                Label("사진 삭제", systemImage: "trash")
            }
            .disabled(selectedAssetIdentifiers.isEmpty || store.isBusy)
        } label: {
            Label("삭제", systemImage: "trash")
        }
        .confirmationDialog(
            selectionDeletionConfirmation?.confirmationTitle ?? "",
            item: $selectionDeletionConfirmation,
            titleVisibility: .visible
        ) { action in
            Button(action.buttonTitle, role: .destructive) {
                deleteSelection(action)
            }
            Button("취소", role: .cancel) {}
        }
        .disabled(selectedAssetIdentifiers.isEmpty || store.isBusy)
    }

    private func deleteCharacter() {
        Task {
            if await store.deleteCharacterAlbum(character.id) {
                dismiss()
            }
        }
    }

    private func deleteSelection(_ action: SelectionDeletionAction) {
        switch action {
        case .character:
            let headIDs = selectedHeadIDs
            Task {
                if await store.reassignHeads(headIDs, to: nil) {
                    finishSelectionDeletion()
                }
            }
        case .photo:
            let assetIdentifiers = selectedAssetIdentifiers
            Task {
                if await store.deleteCharacterAssets(assetIdentifiers) {
                    finishSelectionDeletion()
                }
            }
        }
    }

    private func finishSelectionDeletion() {
        performWithoutAnimation {
            selectedAssetIdentifiers.removeAll()
            isSelecting = false
        }
    }
}

private enum SelectionDeletionAction: Hashable, Identifiable {
    case character
    case photo

    var id: Self { self }

    var confirmationTitle: String {
        switch self {
        case .character:
            "선택한 사진에서 캐릭터를 삭제할까요?"
        case .photo:
            "선택한 사진을 사진 앱에서 삭제할까요?"
        }
    }

    var buttonTitle: String {
        switch self {
        case .character:
            "캐릭터 삭제"
        case .photo:
            "사진 삭제"
        }
    }
}

private struct NavigationPopGestureControl: UIViewControllerRepresentable {
    let isDisabled: Bool

    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.setDisabled(isDisabled)
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restoreGesture()
    }

    @MainActor
    final class Controller: UIViewController {
        private weak var controlledGesture: UIGestureRecognizer?
        private var originalIsEnabled: Bool?
        private var shouldDisable = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyState()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restoreGesture()
        }

        func setDisabled(_ isDisabled: Bool) {
            shouldDisable = isDisabled
            if isDisabled {
                applyState()
            } else {
                restoreGesture()
            }
        }

        func restoreGesture() {
            if let originalIsEnabled {
                controlledGesture?.isEnabled = originalIsEnabled
            }
            controlledGesture = nil
            originalIsEnabled = nil
        }

        private func applyState() {
            guard shouldDisable,
                  let gesture = navigationController?.interactivePopGestureRecognizer else {
                return
            }
            if controlledGesture !== gesture {
                restoreGesture()
                controlledGesture = gesture
                originalIsEnabled = gesture.isEnabled
            }
            gesture.isEnabled = false
        }
    }
}

private extension View {
    @ViewBuilder
    func navigationSubtitleIfAvailable(_ subtitle: String) -> some View {
        if #available(iOS 26.0, *) {
            navigationSubtitle(subtitle)
        } else {
            self
        }
    }

    @ViewBuilder
    func activeCharacterTopScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.automatic, for: .top)
                .scrollEdgeEffectHidden(false, for: .top)
        } else {
            self
        }
    }
}

private struct CharacterHeroSlideshow: View {
    let photos: any PhotoLibraryService
    let assetIdentifiers: [String]
    let characterName: String
    let imageCount: Int
    let onMetadataVisibilityChange: (Bool) -> Void
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex = 0
    @State private var incomingIndex: Int?
    @State private var crossfadeProgress = 0.0
    @State private var images: [String: UIImage] = [:]

    private var currentAssetIdentifier: String? {
        guard assetIdentifiers.indices.contains(currentIndex) else { return nil }
        return assetIdentifiers[currentIndex]
    }

    private var incomingAssetIdentifier: String? {
        guard let incomingIndex,
              assetIdentifiers.indices.contains(incomingIndex) else {
            return nil
        }
        return assetIdentifiers[incomingIndex]
    }

    var body: some View {
        GeometryReader { proxy in
            let request = PhotoThumbnailRequest(
                assetIdentifier: assetIdentifiers.first ?? "",
                viewSize: proxy.size,
                displayScale: displayScale
            )
            let taskID = CharacterHeroSlideshowTaskID(
                assetIdentifiers: assetIdentifiers,
                request: request,
                reduceMotion: reduceMotion
            )
            ZStack {
                Rectangle()
                    .fill(.quaternary)

                if let currentAssetIdentifier,
                   let image = images[currentAssetIdentifier] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height,
                            alignment: .top
                        )
                        .clipped()
                } else {
                    ProgressView()
                }

                if let incomingAssetIdentifier,
                   let image = images[incomingAssetIdentifier] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height,
                            alignment: .top
                        )
                        .clipped()
                        .opacity(crossfadeProgress)
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 0) {
                    Spacer()

                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: characterName)
                            .font(.largeTitle.bold())
                            .lineLimit(2)

                        Text("\(imageCount.formatted())개 항목")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    .onScrollVisibilityChange(
                        threshold: 0.01,
                        onMetadataVisibilityChange
                    )
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .task(id: taskID) {
                guard let request else {
                    images.removeAll()
                    return
                }
                await playSlideshow(
                    requestSize: request.size,
                    reduceMotion: reduceMotion
                )
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(characterName)
        .accessibilityValue("\(imageCount)개 항목")
    }

    @MainActor
    private func playSlideshow(
        requestSize: CGSize,
        reduceMotion: Bool
    ) async {
        performWithoutAnimation {
            currentIndex = 0
            incomingIndex = nil
            crossfadeProgress = 0
            images.removeAll(keepingCapacity: true)
        }
        guard !assetIdentifiers.isEmpty else { return }

        await loadImage(at: currentIndex, requestSize: requestSize)
        guard !reduceMotion, assetIdentifiers.count > 1 else { return }

        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }

            retainOnlyCurrentImage()
            let nextIndex = (currentIndex + 1) % assetIdentifiers.count
            await loadImage(at: nextIndex, requestSize: requestSize)
            guard !Task.isCancelled,
                  images[assetIdentifiers[nextIndex]] != nil else {
                continue
            }

            incomingIndex = nextIndex
            withAnimation(.easeInOut(duration: 0.8)) {
                crossfadeProgress = 1
            }

            do {
                try await Task.sleep(for: .milliseconds(800))
            } catch {
                return
            }

            performWithoutAnimation {
                currentIndex = nextIndex
                incomingIndex = nil
                crossfadeProgress = 0
                retainOnlyCurrentImage()
            }
        }
    }

    @MainActor
    private func loadImage(
        at index: Int,
        requestSize: CGSize
    ) async {
        guard assetIdentifiers.indices.contains(index) else { return }
        let identifier = assetIdentifiers[index]
        guard images[identifier] == nil else { return }

        let image = await photos.thumbnail(
            for: identifier,
            size: requestSize
        )
        guard !Task.isCancelled, let image else { return }
        images[identifier] = image
    }

    @MainActor
    private func retainOnlyCurrentImage() {
        guard let currentAssetIdentifier else {
            images.removeAll(keepingCapacity: true)
            return
        }
        images = images[currentAssetIdentifier].map {
            [currentAssetIdentifier: $0]
        } ?? [:]
    }
}

private struct CharacterHeroSlideshowTaskID: Hashable {
    let assetIdentifiers: [String]
    let request: PhotoThumbnailRequest?
    let reduceMotion: Bool
}

struct SquarePhotoTransitionButton: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    let sourceID: UUID
    let accessibilityLabel: String
    let isSelecting: Bool
    let isSelected: Bool
    let onToggleSelection: () -> Void
    let onOpen: (UIImage?) -> Void
    @Environment(\.displayScale) private var displayScale
    @State private var transitionImage: UIImage?

    init(
        photos: any PhotoLibraryService,
        assetIdentifier: String,
        sourceID: UUID,
        accessibilityLabel: String,
        isSelecting: Bool = false,
        isSelected: Bool = false,
        onToggleSelection: @escaping () -> Void = {},
        onOpen: @escaping (UIImage?) -> Void
    ) {
        self.photos = photos
        self.assetIdentifier = assetIdentifier
        self.sourceID = sourceID
        self.accessibilityLabel = accessibilityLabel
        self.isSelecting = isSelecting
        self.isSelected = isSelected
        self.onToggleSelection = onToggleSelection
        self.onOpen = onOpen
    }

    var body: some View {
        Button {
            if isSelecting {
                onToggleSelection()
            } else {
                onOpen(transitionImage)
            }
        } label: {
            GeometryReader { proxy in
                let request = PhotoThumbnailRequest(
                    assetIdentifier: assetIdentifier,
                    viewSize: proxy.size,
                    displayScale: displayScale
                )
                ZStack {
                    Rectangle().fill(.quaternary)
                    if let transitionImage {
                        Image(uiImage: transitionImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .overlay {
                    PhotoBrowserThumbnailSource(
                        id: sourceID,
                        image: transitionImage,
                        cornerRadius: 4
                    )
                    .allowsHitTesting(false)
                }
                .overlay {
                    SelectionThumbnailOverlay(
                        isSelected: isSelecting && isSelected
                    )
                }
                .task(id: request) {
                    guard let request else {
                        transitionImage = nil
                        return
                    }
                    transitionImage = await photos.thumbnail(
                        for: request.assetIdentifier,
                        size: request.size
                    )
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoAnimationSelectionButtonStyle())
        .accessibilityLabel(
            isSelecting
                ? (isSelected ? "사진 선택 해제" : "사진 선택")
                : accessibilityLabel
        )
    }
}
