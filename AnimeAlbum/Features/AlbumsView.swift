import PhotosUI
import SwiftUI
import UIKit

struct AlbumsView: View {
    let store: AppStore
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var navigationPath = NavigationPath()
    @State private var presentedSheet: AlbumsSheetDestination?
    @State private var isAnalysisStatusDismissed = false
    @Namespace private var characterTransitionNamespace
    @Namespace private var analysisStatusTransitionNamespace
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]
    private static let analysisStatusTransitionID = "analysis-status"

    var body: some View {
        NavigationStack(path: $navigationPath) {
            albumsList
                .navigationTitle("캐릭터")
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            presentedSheet = .settings
                        } label: {
                            Label("설정", systemImage: "gearshape")
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        PhotosPicker(
                            selection: $selectedItems,
                            maxSelectionCount: nil,
                            selectionBehavior: .default,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            Label("사진 추가", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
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
                .analysisStatusBar(
                    store: store,
                    isPresented: showsAnalysisStatus,
                    onOpen: openAnalysisStatus,
                    onDismiss: dismissAnalysisStatus,
                    transitionSourceID: Self.analysisStatusTransitionID,
                    transitionNamespace: analysisStatusTransitionNamespace
                )
        }
        .onChange(of: store.analysisLifecycleEvent) { _, event in
            if event.isStarted {
                isAnalysisStatusDismissed = false
            }
        }
        .onChange(of: store.characterAlbumNavigationRequest) { _, request in
            guard let request else { return }
            openCharacterAlbum(request.characterID)
            store.characterAlbumNavigationRequest = nil
        }
        .sheet(item: $presentedSheet) { destination in
            switch destination {
            case .analysisStatus(let sourceID):
                NavigationStack {
                    AnalysisStatusView(store: store)
                }
                .navigationTransition(
                    .zoom(
                        sourceID: sourceID,
                        in: analysisStatusTransitionNamespace
                    )
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            case .settings:
                NavigationStack {
                    AlbumSettingsView(
                        store: store,
                        onReset: resetAlbumDatabase
                    )
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var albumsList: some View {
        List {
            if !reviewNavigationItems.isEmpty {
                Section {
                    ForEach(reviewNavigationItems) { item in
                        ReviewNavigationCell(item: item)
                    }
                }
            }

            Section {
                characterAlbumsGrid
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemBackground))
        .refreshable {
            await refreshAlbums()
        }
        .navigationDestination(for: AlbumsNavigationRoute.self) { route in
            switch route {
            case .unresolved:
                UnresolvedView(
                    store: store,
                    onOpenCluster: openUnresolvedCluster
                )
            case .unresolvedCluster(let clusterID):
                if let cluster = store.unresolvedClusters.first(
                    where: { $0.id == clusterID }
                ) {
                    UnresolvedClusterDetailView(
                        store: store,
                        cluster: cluster
                    )
                }
            case .duplicates:
                DuplicateImagesView(store: store)
            case .character(let characterID):
                if let character = store.characters.first(
                    where: { $0.id == characterID }
                ) {
                    CharacterDetailView(
                        store: store,
                        character: character
                    )
                    .navigationTransition(
                        .zoom(
                            sourceID: character.id,
                            in: characterTransitionNamespace
                        )
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var characterAlbumsGrid: some View {
        if store.characters.isEmpty {
            ContentUnavailableView(
                "아직 앨범이 없습니다",
                systemImage: "photo.stack"
            )
            .frame(maxWidth: .infinity, minHeight: 320)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } else {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(store.characters) { character in
                    Button {
                        navigationPath.append(
                            AlbumsNavigationRoute.character(character.id)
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
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(
                EdgeInsets(
                    top: 0,
                    leading: 0,
                    bottom: 0,
                    trailing: 0
                )
            )
        }
    }

    private var reviewNavigationItems: [ReviewNavigationItem] {
        var items: [ReviewNavigationItem] = []

        if !store.unresolvedClusters.isEmpty {
            items.append(
                ReviewNavigationItem(
                    id: .unresolved,
                    title: "검토 필요",
                    systemImage:
                        "person.crop.circle.badge.questionmark",
                    count: store.unresolvedClusters.count
                )
            )
        }

        if !store.duplicateImageGroups.isEmpty {
            items.append(
                ReviewNavigationItem(
                    id: .duplicates,
                    title: "중복됨",
                    systemImage: "square.on.square",
                    count: store.duplicateImageGroups.count
                )
            )
        }

        return items
    }

    private func openAnalysisStatus() {
        presentedSheet = .analysisStatus(
            sourceID: Self.analysisStatusTransitionID
        )
    }

    private func dismissAnalysisStatus() {
        isAnalysisStatusDismissed = true
    }

    private func openUnresolvedCluster(_ clusterID: Int) {
        navigationPath.append(
            AlbumsNavigationRoute.unresolvedCluster(clusterID)
        )
    }

    private func openCharacterAlbum(_ characterID: UInt64) {
        guard store.characters.contains(where: { $0.id == characterID }) else {
            return
        }
        presentedSheet = nil
        var path = NavigationPath()
        path.append(AlbumsNavigationRoute.character(characterID))
        navigationPath = path
    }

    private var showsAnalysisStatus: Bool {
        navigationPath.isEmpty
            && !isAnalysisStatusDismissed
            && (store.isAnalyzingAssets || store.hasAnalysisReview)
    }

    @MainActor
    private func refreshAlbums() async {
        await store.syncNewAssets()
    }

    @MainActor
    private func resetAlbumDatabase() async {
        await store.resetAlbumDatabase()
    }
}

private enum AlbumsSheetDestination: Identifiable {
    case analysisStatus(sourceID: String)
    case settings

    var id: String {
        switch self {
        case .analysisStatus:
            "analysis-status"
        case .settings:
            "settings"
        }
    }
}

private enum AlbumsNavigationRoute: Hashable {
    case unresolved
    case unresolvedCluster(Int)
    case duplicates
    case character(UInt64)
}

private struct ReviewNavigationItem: Identifiable {
    let id: AlbumsNavigationRoute
    let title: String
    let systemImage: String
    let count: Int
}

private struct ReviewNavigationCell: View {
    let item: ReviewNavigationItem

    var body: some View {
        NavigationLink(value: item.id) {
            Label(item.title, systemImage: item.systemImage)
                .badge(item.count)
        }
        .listRowBackground(Color(uiColor: .tertiarySystemFill))
        .accessibilityValue("\(item.count)개")
    }
}

private struct DuplicateImagesView: View {
    let store: AppStore
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var viewerGroup: DuplicateImageGroup?
    @State private var mergingGroupID: DuplicateImageGroup.ID?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24) {
                if store.duplicateImageGroups.isEmpty {
                    if store.hasDuplicateImageScanError {
                        ContentUnavailableView {
                            Label(
                                "중복 이미지를 확인할 수 없습니다",
                                systemImage: "exclamationmark.triangle"
                            )
                        } actions: {
                            Button("다시 시도") {
                                Task {
                                    await store.refreshDuplicateImages()
                                }
                            }
                            .disabled(
                                store.isLoadingDuplicateImages
                                    || store.isBusy
                            )
                        }
                        .containerRelativeFrame(.vertical)
                    } else {
                        ContentUnavailableView {
                            Label(
                                "중복 이미지가 없습니다",
                                systemImage: "checkmark.circle"
                            )
                        }
                        .containerRelativeFrame(.vertical)
                    }
                } else {
                    ForEach(store.duplicateImageGroups) { group in
                        DuplicateImageGroupSection(
                            store: store,
                            group: group,
                            isMerging: mergingGroupID == group.id,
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
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await store.refreshDuplicateImages()
        }
        .navigationTitle("중복됨")
        .navigationBarTitleDisplayMode(.large)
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
        guard mergingGroupID == nil,
              !store.isLoadingDuplicateImages else {
            return
        }
        mergingGroupID = group.id
        defer {
            if mergingGroupID == group.id {
                mergingGroupID = nil
            }
        }

        let didMerge = await store.mergeDuplicateImages(
            in: group,
            keeping: keeperIdentifier
        )
        guard didMerge else { return }
        withAnimation {
            store.duplicateImageGroups.removeAll { $0.id == group.id }
        }
    }
}

private struct DuplicateImageGroupSection: View {
    let store: AppStore
    let group: DuplicateImageGroup
    let isMerging: Bool
    let onOpen: (PhotoAssetDetails, UUID, UIImage?) -> Void
    let onMerge: @MainActor (String) async -> Void
    @State private var isConfirmationPresented = false

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 2),
        count: 3
    )

    private var gridItems: [DuplicateImageGridItem] {
        group.assets.compactMap { asset in
            store.headsByAssetIdentifier[asset.assetIdentifier]?.first.map {
                DuplicateImageGridItem(asset: asset, sourceID: $0.id)
            }
        }
    }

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
                ForEach(gridItems) { item in
                    DuplicateImageGridButton(
                        photos: store.photos,
                        asset: item.asset,
                        sourceID: item.sourceID
                    ) { image in
                        onOpen(item.asset, item.sourceID, image)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mergeButton: some View {
        mergeConfirmationTrigger
            .buttonStyle(.bordered)
            .disabled(store.isBusy)
    }

    private var mergeConfirmationTrigger: some View {
        Button {
            isConfirmationPresented = true
        } label: {
            Text("병합")
                .opacity(isMerging ? 0 : 1)
                .overlay {
                    if isMerging {
                        ProgressView()
                            .controlSize(.small)
                    }
            }
        }
        .accessibilityLabel(isMerging ? "병합 중" : "병합")
        .confirmationDialog(
            "최고 해상도 이미지만 유지하고 나머지 이미지는 삭제됩니다.",
            isPresented: $isConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("병합", role: .destructive) {
                mergeRecommendedImage()
            }
            Button("취소", role: .cancel) {}
        }
    }

    private func mergeRecommendedImage() {
        guard let keeperIdentifier =
            group.recommendedKeeperIdentifier else {
            return
        }
        Task { await onMerge(keeperIdentifier) }
    }
}

private struct DuplicateImageGridItem: Identifiable {
    var id: String { asset.id }
    let asset: PhotoAssetDetails
    let sourceID: UUID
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
    @Environment(\.dismiss) private var dismiss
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
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if #available(iOS 26.0, *) {
                    Button(role: .close) {
                        dismiss()
                    }
                } else {
                    Button {
                        dismiss()
                    } label: {
                        Label("닫기", systemImage: "xmark")
                    }
                }
            }
        }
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
