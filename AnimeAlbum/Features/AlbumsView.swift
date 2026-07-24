import PhotosUI
import SwiftUI
import UIKit

struct AlbumsView: View {
    let store: AppStore
    @State private var selectedTab: AlbumTab = .characters
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var characterPath = NavigationPath()
    @State private var unresolvedPath = NavigationPath()
    @State private var duplicatesPath = NavigationPath()
    @State private var settingsPath = NavigationPath()
    @State private var duplicateGroups: [DuplicateImageGroup] = []
    @State private var isLoadingDuplicates = true
    @State private var hasDuplicateScanError = false
    @State private var analysisStatusPresentation: AnalysisStatusPresentation?
    @State private var isAnalysisStatusDismissed = false
    @State private var isCharacterBottomToolbarPresented = false
    @State private var isUnresolvedBottomToolbarPresented = false
    @Namespace private var characterTransitionNamespace
    @Namespace private var analysisStatusTransitionNamespace
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        Group {
            if #available(iOS 26.1, *) {
                minimizingTabs
                    .tabViewBottomAccessory(
                        isEnabled: showsAnalysisStatus
                    ) {
                        AnalysisStatusTabAccessory(
                            store: store,
                            onOpen: openAnalysisStatus,
                            onDismiss: dismissAnalysisStatus,
                            transitionSourceID: selectedTab.analysisStatusTransitionID,
                            transitionNamespace: analysisStatusTransitionNamespace
                        )
                    }
            } else if #available(iOS 26.0, *) {
                if showsAnalysisStatus {
                    minimizingTabs
                        .tabViewBottomAccessory {
                            AnalysisStatusTabAccessory(
                                store: store,
                                onOpen: openAnalysisStatus,
                                onDismiss: dismissAnalysisStatus,
                                transitionSourceID: selectedTab.analysisStatusTransitionID,
                                transitionNamespace: analysisStatusTransitionNamespace
                            )
                        }
                } else {
                    minimizingTabs
                }
            } else {
                tabs
            }
        }
        .task(id: store.analysisLifecycleEvent) {
            if store.analysisLifecycleEvent.isStarted {
                isAnalysisStatusDismissed = false
                return
            }
            await scanDuplicateImages()
        }
        .sheet(item: $analysisStatusPresentation) { presentation in
            NavigationStack {
                AnalysisStatusView(store: store)
                    .toolbarVisibility(.hidden, for: .navigationBar)
            }
            .navigationTransition(
                .zoom(
                    sourceID: presentation.sourceID,
                    in: analysisStatusTransitionNamespace
                )
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    @available(iOS 26.0, *)
    private var minimizingTabs: some View {
        tabs
            .tabBarMinimizeBehavior(.onScrollDown)
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            Tab("캐릭터", systemImage: "person.2", value: AlbumTab.characters) {
                characterTab
            }

            Tab(
                "미등록",
                systemImage: "person.crop.circle.badge.questionmark",
                value: AlbumTab.unresolved
            ) {
                unresolvedTab
            }
            .badge(store.unresolvedClusters.count)

            Tab(
                "중복됨",
                systemImage: "square.on.square",
                value: AlbumTab.duplicates
            ) {
                duplicatesTab
            }
            .badge(duplicateGroups.count)

            Tab("설정", systemImage: "gearshape", value: AlbumTab.settings) {
                settingsTab
            }
        }
    }

    private var characterTab: some View {
        NavigationStack(path: $characterPath) {
            ScrollView {
                VStack(spacing: 16) {
                    if store.characters.isEmpty {
                        ContentUnavailableView("아직 앨범이 없습니다", systemImage: "photo.stack")
                            .padding(.top, 80)
                    } else {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(store.characters) { character in
                                NavigationLink {
                                    CharacterDetailView(
                                        store: store,
                                        character: character,
                                        isBottomToolbarPresented:
                                            $isCharacterBottomToolbarPresented
                                    )
                                        .navigationTransition(
                                            .zoom(
                                                sourceID: character.id,
                                                in: characterTransitionNamespace
                                            )
                                        )
                                } label: {
                                    CharacterAlbumCard(
                                        photos: store.photos,
                                        character: character,
                                        representativeHead: store.headsByID[
                                            character.representativeHeadID
                                        ]
                                    )
                                    .matchedTransitionSource(
                                        id: character.id,
                                        in: characterTransitionNamespace
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }.padding()
                    }
                }
            }
            .refreshable {
                await store.syncNewAssets()
            }
            .navigationTitle("캐릭터")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(
                        selection: $selectedItems,
                        maxSelectionCount: AppConstants.maximumPhotoBatchSize,
                        selectionBehavior: .default,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label("사진 추가", systemImage: "plus")
                    }
                    .disabled(store.isBusy)
                }
            }
            .onChange(of: selectedItems) { _, items in
                let assetIdentifiers = items.compactMap(\.itemIdentifier)
                guard !assetIdentifiers.isEmpty else { return }
                selectedItems.removeAll()

                Task {
                    await store.addSelectedAssets(assetIdentifiers)
                }
            }
        }
        .analysisStatusBar(
            store: store,
            isPresented: showsAnalysisStatus,
            onOpen: openAnalysisStatus,
            transitionSourceID: AlbumTab.characters.analysisStatusTransitionID,
            transitionNamespace: analysisStatusTransitionNamespace
        )
    }

    private var unresolvedTab: some View {
        NavigationStack(path: $unresolvedPath) {
            UnresolvedView(
                store: store,
                isBottomToolbarPresented: $isUnresolvedBottomToolbarPresented
            )
        }
        .analysisStatusBar(
            store: store,
            isPresented: showsAnalysisStatus,
            onOpen: openAnalysisStatus,
            transitionSourceID: AlbumTab.unresolved.analysisStatusTransitionID,
            transitionNamespace: analysisStatusTransitionNamespace
        )
    }

    private var duplicatesTab: some View {
        NavigationStack(path: $duplicatesPath) {
            DuplicateImagesView(
                store: store,
                groups: $duplicateGroups,
                isLoading: $isLoadingDuplicates,
                hasError: $hasDuplicateScanError,
                onScan: scanDuplicateImages
            )
        }
        .analysisStatusBar(
            store: store,
            isPresented: showsAnalysisStatus,
            onOpen: openAnalysisStatus,
            transitionSourceID: AlbumTab.duplicates.analysisStatusTransitionID,
            transitionNamespace: analysisStatusTransitionNamespace
        )
    }

    private var settingsTab: some View {
        NavigationStack(path: $settingsPath) {
            AlbumSettingsView(
                store: store,
                onReset: resetAlbumDatabase
            )
        }
        .analysisStatusBar(
            store: store,
            isPresented: showsAnalysisStatus,
            onOpen: openAnalysisStatus,
            transitionSourceID: AlbumTab.settings.analysisStatusTransitionID,
            transitionNamespace: analysisStatusTransitionNamespace
        )
    }

    private func openAnalysisStatus() {
        analysisStatusPresentation = AnalysisStatusPresentation(
            sourceID: selectedTab.analysisStatusTransitionID
        )
    }

    private func dismissAnalysisStatus() {
        withAnimation(.snappy) {
            isAnalysisStatusDismissed = true
        }
    }

    private var showsAnalysisStatus: Bool {
        !isAnalysisStatusDismissed
            && !isSelectedTabBottomToolbarPresented
            && (store.isAnalyzingAssets || store.hasAnalysisReview)
    }

    private var isSelectedTabBottomToolbarPresented: Bool {
        switch selectedTab {
        case .characters:
            isCharacterBottomToolbarPresented
        case .unresolved:
            isUnresolvedBottomToolbarPresented
        case .duplicates, .settings:
            false
        }
    }

    @MainActor
    private func scanDuplicateImages() async {
        isLoadingDuplicates = true
        hasDuplicateScanError = false
        do {
            let summary = try await store.duplicateImageScanSummary()
            guard !Task.isCancelled else { return }
            duplicateGroups = summary.groups
            isLoadingDuplicates = false
        } catch is CancellationError {
            return
        } catch {
            hasDuplicateScanError = true
            isLoadingDuplicates = false
        }
    }

    @MainActor
    private func resetAlbumDatabase() async {
        await store.resetAlbumDatabase()
        await scanDuplicateImages()
    }
}

private enum AlbumTab: Hashable {
    case characters
    case unresolved
    case duplicates
    case settings

    var analysisStatusTransitionID: String {
        switch self {
        case .characters: "analysis-status-characters"
        case .unresolved: "analysis-status-unresolved"
        case .duplicates: "analysis-status-duplicates"
        case .settings: "analysis-status-settings"
        }
    }
}

private struct AnalysisStatusPresentation: Identifiable {
    let sourceID: String

    var id: String { sourceID }
}

private struct DuplicateImagesView: View {
    let store: AppStore
    @Binding var groups: [DuplicateImageGroup]
    @Binding var isLoading: Bool
    @Binding var hasError: Bool
    let onScan: @MainActor () async -> Void
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var viewerGroup: DuplicateImageGroup?

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .accessibilityLabel("중복 이미지 확인 중")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if hasError {
                ContentUnavailableView {
                    Label(
                        "중복 이미지를 확인할 수 없습니다",
                        systemImage: "exclamationmark.triangle"
                    )
                } actions: {
                    Button("다시 시도") {
                        Task { await onScan() }
                    }
                }
            } else if groups.isEmpty {
                ContentUnavailableView {
                    Label("중복 이미지가 없습니다", systemImage: "checkmark.circle")
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 24) {
                        ForEach(groups) { group in
                            DuplicateImageGroupSection(
                                store: store,
                                group: group,
                                onOpen: { asset, sourceID, image in
                                    openViewer(
                                        group: group,
                                        asset: asset,
                                        sourceID: sourceID,
                                        image: image
                                    )
                                },
                                onMerge: { keeperIdentifier in
                                    await merge(
                                        group,
                                        keeping: keeperIdentifier
                                    )
                                }
                            )
                        }
                    }
                    .padding(.vertical, 16)
                }
                .refreshable {
                    await onScan()
                }
            }
        }
        .navigationTitle("중복됨")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await onScan() }
                } label: {
                    Label("다시 확인", systemImage: "arrow.clockwise")
                }
                .disabled(isLoading || store.isBusy)
            }
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                guard let group = viewerGroup,
                      let headID = headIDs.first,
                      let keeperIdentifier = store.headsByID[headID]?
                        .assetIdentifier else {
                    return
                }
                Task {
                    await merge(group, keeping: keeperIdentifier)
                    viewerGroup = nil
                }
            }
            .frame(width: 0, height: 0)
        }
    }

    @MainActor
    private func openViewer(
        group: DuplicateImageGroup,
        asset: PhotoAssetDetails,
        sourceID: UUID,
        image: UIImage?
    ) {
        let items = group.assets.compactMap {
            candidate -> PhotoBrowserItem? in
            guard let candidateSourceID = store.headsByAssetIdentifier[
                candidate.assetIdentifier
            ]?.first?.id else {
                return nil
            }
            return PhotoBrowserItem(
                id: candidateSourceID,
                assetIdentifier: candidate.assetIdentifier,
                title: "\(candidate.pixelWidth) × \(candidate.pixelHeight)",
                subtitle: candidate.format,
                actionIDs: [candidateSourceID],
                annotationHeads: [],
                transitionCropRect: nil
            )
        }
        guard !items.isEmpty else { return }
        viewerGroup = group
        photoBrowserRequest = PhotoBrowserRequest(
            items: items,
            initialItemID: sourceID,
            initialImage: image,
            actionConfiguration: .duplicateMerge
        )
    }

    @MainActor
    private func merge(
        _ group: DuplicateImageGroup,
        keeping keeperIdentifier: String
    ) async {
        let didMerge = await store.mergeDuplicateImages(
            in: group,
            keeping: keeperIdentifier
        )
        guard didMerge else { return }
        withAnimation {
            groups.removeAll { $0.id == group.id }
        }
    }
}

private struct DuplicateImageGroupSection: View {
    let store: AppStore
    let group: DuplicateImageGroup
    let onOpen: (PhotoAssetDetails, UUID, UIImage?) -> Void
    let onMerge: @MainActor (String) async -> Void
    @State private var isConfirmationPresented = false

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 2),
        count: 3
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(group.assets.count)개 중복 이미지")
                    .font(.headline)

                Spacer()

                mergeButton
            }
            .padding(.horizontal, 16)

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(group.assets) { asset in
                    if let sourceID = store.headsByAssetIdentifier[
                        asset.assetIdentifier
                    ]?.first?.id {
                        DuplicateImageGridButton(
                            photos: store.photos,
                            asset: asset,
                            sourceID: sourceID
                        ) { image in
                            onOpen(asset, sourceID, image)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var mergeButton: some View {
        if store.isMergingDuplicateImages {
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("병합 중")
        } else if #available(iOS 26.0, *) {
            mergeConfirmationTrigger
                .buttonStyle(.glass)
        } else {
            mergeConfirmationTrigger
                .buttonStyle(.bordered)
        }
    }

    private var mergeConfirmationTrigger: some View {
        Button("병합") {
            isConfirmationPresented = true
        }
        .confirmationDialog(
            "최고 해상도 이미지만 유지하고 나머지 이미지는 삭제됩니다.",
            isPresented: $isConfirmationPresented,
            titleVisibility: .visible
        ) {
            mergeConfirmationActions
        }
    }

    @ViewBuilder
    private var mergeConfirmationActions: some View {
        Button("병합", role: .destructive) {
            guard let keeperIdentifier =
                group.recommendedKeeperIdentifier else {
                return
            }
            Task { await onMerge(keeperIdentifier) }
        }
        Button("취소", role: .cancel) {
        }
    }
}

private struct DuplicateImageGridButton: View {
    let photos: any PhotoLibraryService
    let asset: PhotoAssetDetails
    let sourceID: UUID
    let onOpen: (UIImage?) -> Void

    var body: some View {
        SquarePhotoTransitionButton(
            photos: photos,
            assetIdentifier: asset.assetIdentifier,
            sourceID: sourceID,
            accessibilityLabel: "중복 이미지 보기",
            onOpen: onOpen
        )
        .overlay(alignment: .bottomLeading) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Text("\(asset.pixelWidth) × \(asset.pixelHeight)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(
                        minWidth: 0,
                        maxWidth: .infinity,
                        minHeight: 0,
                        maxHeight: .infinity,
                        alignment: .bottomLeading
                    )
                    .padding(.horizontal, 8)
                    .padding(.bottom, 7)
                    .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
            }
            .frame(height: 48)
            .frame(minWidth: 0, maxWidth: .infinity)
            .allowsHitTesting(false)
        }
        .accessibilityValue(
            "\(asset.pixelWidth) 곱하기 \(asset.pixelHeight)"
        )
    }
}

private struct AlbumSettingsView: View {
    let store: AppStore
    let onReset: @MainActor () async -> Void
    @State private var isResetConfirmationPresented = false

    var body: some View {
        List {
            Section("앨범 관리") {
                Button(role: .destructive) {
                    isResetConfirmationPresented = true
                } label: {
                    Label("DB 앨범 초기화", systemImage: "trash")
                }
                .disabled(store.isBusy)
            }
        }
        .navigationTitle("설정")
        .navigationBarTitleDisplayMode(.large)
        .alert(
            "DB 앨범을 초기화할까요?",
            isPresented: $isResetConfirmationPresented
        ) {
            Button("취소", role: .cancel) {}
            Button("초기화", role: .destructive) {
                Task { await onReset() }
            }
        } message: {
            Text("캐릭터 앨범과 분석 기록이 모두 삭제됩니다. 사진 앱의 원본 사진과 기존 사진 앨범은 삭제되지 않습니다.")
        }
    }
}
private struct CharacterAlbumCard: View {
    let photos: any PhotoLibraryService
    let character: CharacterRecord
    let representativeHead: HeadDetection?

    var body: some View {
        thumbnail
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 180)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                nameOverlay
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(character.label)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let representativeHead {
            CroppedHeadThumbnailView(
                photos: photos,
                head: representativeHead
            )
        } else {
            PhotoThumbnailView(
                photos: photos,
                assetIdentifier: character.representativeAssetIdentifier
            )
        }
    }

    private var nameOverlay: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )

            Text(verbatim: character.label)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(
                    minWidth: 0,
                    maxWidth: .infinity,
                    minHeight: 0,
                    maxHeight: .infinity,
                    alignment: .bottomLeading
                )
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
                .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
        }
        .frame(height: 72)
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}
