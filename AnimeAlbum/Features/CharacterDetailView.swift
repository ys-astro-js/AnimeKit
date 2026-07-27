import SwiftUI
import UIKit

struct CharacterDetailView: View {
    let store: AppStore
    let character: CharacterRecord
    @Binding var isBottomToolbarPresented: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: HeadAssignmentRequest?
    @State private var showsNavigationTitle = false
    @State private var isSelecting = false
    @State private var selectedAssetIdentifiers = Set<String>()
    @State private var isRenameAlertPresented = false
    @State private var proposedAlbumName = ""
    @State private var selectionFrames: [String: CGRect] = [:]
    @State private var dragSelectionState: CharacterPhotoGridDragSelectionState?
    @State private var usesToolbarAssignmentTransition = false
    @State private var stableHeroHeight: CGFloat?
    @State private var heroLayoutWidth: CGFloat?
    @Namespace private var toolbarTransitionNamespace
    private let gridSpacing: CGFloat = 2
    private let navigationTitleRevealProgress: CGFloat = 0.72
    private let assignmentTransitionID = "character-assignment"

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: gridSpacing),
            count: 3
        )
    }

    private var currentCharacter: CharacterRecord {
        store.characters.first(where: { $0.id == character.id }) ?? character
    }

    private var memberAssets: [CharacterAlbumAsset] {
        store.assetsByCharacterID[character.id, default: []]
    }

    private var photoBrowserItems: [PhotoBrowserItem] {
        memberAssets.compactMap { asset in
            guard let sourceID = asset.heads.first?.id else { return nil }
            return PhotoBrowserItem(
                id: sourceID,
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

            ScrollView {
                LazyVStack(spacing: gridSpacing) {
                    CharacterHeroSlideshow(
                        photos: store.photos,
                        assetIdentifiers: heroAssetIdentifiers,
                        characterName: currentCharacter.label,
                        imageCount: memberAssets.count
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
                        LazyVGrid(columns: columns, spacing: gridSpacing) {
                            ForEach(memberAssets) { asset in
                                if let sourceID = asset.heads.first?.id {
                                    SquarePhotoTransitionButton(
                                        photos: store.photos,
                                        assetIdentifier: asset.assetIdentifier,
                                        sourceID: sourceID,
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
                                            initialItemID: sourceID,
                                            initialImage: image
                                        )
                                    }
                                    .background {
                                        if isSelecting {
                                            GeometryReader { proxy in
                                                Color.clear.preference(
                                                    key: CharacterPhotoGridSelectionFramePreferenceKey.self,
                                                    value: [
                                                        asset.assetIdentifier: proxy.frame(
                                                            in: .global
                                                        )
                                                    ]
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.bottom, gridSpacing)
                        .onPreferenceChange(
                            CharacterPhotoGridSelectionFramePreferenceKey.self
                        ) {
                            guard selectionFrames != $0 else { return }
                            selectionFrames = $0
                        }
                        .background {
                            HorizontalPhotoSelectionInteraction(
                                isEnabled: isSelecting,
                                canBegin: { assetIndex(at: $0) != nil },
                                onBegan: updateDragSelection,
                                onChanged: updateDragSelection,
                                onEnded: { dragSelectionState = nil }
                            )
                        }
                    }
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let offset = max(
                    0,
                    geometry.contentOffset.y + geometry.contentInsets.top
                )
                return offset / heroHeight >= navigationTitleRevealProgress
            } action: { _, shouldShowTitle in
                guard showsNavigationTitle != shouldShowTitle else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    showsNavigationTitle = shouldShowTitle
                }
            }
            .controlsTopScrollEdgeEffect(
                isHidden: !showsNavigationTitle
            )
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
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbarBackgroundVisibility(
            showsNavigationTitle ? .visible : .hidden,
            for: .navigationBar
        )
        .toolbar {
            if isSelecting {
                ToolbarItem(
                    placement: .topBarLeading
                ) {
                    toggleAllSelectionButton
                }
            }

            ToolbarItem(placement: .principal) {
                if showsNavigationTitle {
                    Text(verbatim: currentCharacter.label)
                        .font(.headline)
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }

            if #available(iOS 26.0, *) {
                if !isSelecting {
                    ToolbarItem(
                        placement: .topBarTrailing
                    ) {
                        albumActionsMenu
                    }

                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }

                if isSelecting {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .close) {
                            toggleSelecting()
                        }
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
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
            .disabled(
                proposedAlbumName
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
            )
        } message: {
            Text("앱과 사진 앱의 앨범 이름을 함께 변경합니다.")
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

    private func updateDragSelection(at location: CGPoint) {
        guard isSelecting else { return }

        guard let anchorIndex = dragSelectionState?.anchorIndex
            ?? assetIndex(at: location),
              let currentIndex = assetIndex(at: location),
              memberAssets.indices.contains(anchorIndex) else { return }

        let state = dragSelectionState ?? CharacterPhotoGridDragSelectionState(
            anchorIndex: anchorIndex,
            initialSelection: selectedAssetIdentifiers,
            shouldSelect: !selectedAssetIdentifiers.contains(
                memberAssets[anchorIndex].assetIdentifier
            )
        )
        guard state.currentIndex != currentIndex else { return }

        let lowerBound = min(state.anchorIndex, currentIndex)
        let upperBound = max(state.anchorIndex, currentIndex)
        let activeRange = Set(
            memberAssets[lowerBound...upperBound].map(\.assetIdentifier)
        )
        var selection = state.initialSelection
        if state.shouldSelect {
            selection.formUnion(activeRange)
        } else {
            selection.subtract(activeRange)
        }

        var updatedState = state
        updatedState.currentIndex = currentIndex
        dragSelectionState = updatedState
        guard selection != selectedAssetIdentifiers else { return }
        performWithoutAnimation {
            selectedAssetIdentifiers = selection
        }
    }

    private func assetIndex(at location: CGPoint) -> Int? {
        guard let assetIdentifier = selectionFrames.first(where: { _, frame in
            frame.contains(location)
        })?.key else { return nil }
        return memberAssets.firstIndex {
            $0.assetIdentifier == assetIdentifier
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

    private var albumActionsMenu: some View {
        Menu {
            Button {
                proposedAlbumName = currentCharacter.label
                isRenameAlertPresented = true
            } label: {
                Label("앨범 이름 변경", systemImage: "pencil")
            }
        } label: {
            Label("앨범 더 보기", systemImage: "ellipsis")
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
}

private struct CharacterPhotoGridDragSelectionState {
    let anchorIndex: Int
    let initialSelection: Set<String>
    let shouldSelect: Bool
    var currentIndex: Int?
}

private struct CharacterPhotoGridSelectionFramePreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(
        value: inout [String: CGRect],
        nextValue: () -> [String: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, newValue in newValue })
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
    func controlsTopScrollEdgeEffect(isHidden: Bool) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(isHidden, for: .top)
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
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex = 0
    @State private var images: [String: UIImage] = [:]

    private var currentAssetIdentifier: String? {
        guard assetIdentifiers.indices.contains(currentIndex) else { return nil }
        return assetIdentifiers[currentIndex]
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
                        .id(currentAssetIdentifier)
                        .transition(.opacity)
                } else {
                    ProgressView()
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 4) {
                    Spacer()

                    Text(verbatim: characterName)
                        .font(.largeTitle.bold())
                        .lineLimit(2)

                    Text("이미지 \(imageCount.formatted())장")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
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
        .accessibilityValue("이미지 \(imageCount)장")
    }

    @MainActor
    private func playSlideshow(
        requestSize: CGSize,
        reduceMotion: Bool
    ) async {
        currentIndex = 0
        images.removeAll(keepingCapacity: true)
        guard !assetIdentifiers.isEmpty else { return }

        await loadImage(at: currentIndex, requestSize: requestSize)
        guard !reduceMotion, assetIdentifiers.count > 1 else { return }

        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }

            retainOnlyCurrentImage()
            let nextIndex = (currentIndex + 1) % assetIdentifiers.count
            await loadImage(at: nextIndex, requestSize: requestSize)
            guard !Task.isCancelled else { return }

            withAnimation(.easeInOut) {
                currentIndex = nextIndex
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
