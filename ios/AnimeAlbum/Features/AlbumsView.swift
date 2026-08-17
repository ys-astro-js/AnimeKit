import PhotosUI
import SwiftUI
import UIKit

struct AlbumsView: View {
    @Environment(AppStore.self) private var store
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var navigationPath = NavigationPath()
    @State private var presentedSheet: AlbumsSheetDestination?
    @State private var isAnalysisStatusDismissed = false
    @State private var hydratedCharacterThumbnails:
        [CharacterAlbumThumbnailRequest: UIImage] = [:]
    @State private var hydratedCharacterThumbnailRequests:
        [CharacterAlbumThumbnailRequest] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var characterTransitionNamespace
    @Namespace private var analysisStatusTransitionNamespace
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]
    private static let analysisStatusTransitionID = "analysis-status"
    private static let initialThumbnailCount = 10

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
                        .disabled(store.isPreparingInitialContent)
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
                        .disabled(
                            store.isPreparingInitialContent || store.isBusy
                        )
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
                        onResetCharacterData: resetCharacterData,
                        onResetAlbums: resetAlbums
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
            .animation(
                characterAlbumsTransitionAnimation,
                value: showsCharacterAlbumsSkeleton
            )
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemBackground))
        .task(id: characterThumbnailPreheatTaskID) {
            let requests = initialCharacterThumbnailRequests
            let cachedImages = await CharacterAlbumThumbnailCache.shared
                .cachedImages(for: requests)
            guard !Task.isCancelled else { return }
            hydratedCharacterThumbnails = cachedImages
            hydratedCharacterThumbnailRequests = requests

            await CharacterAlbumThumbnailCache.shared.preheat(
                requests,
                keeping: characterThumbnailRequests,
                photos: store.photos,
                removesObsoleteFiles: !store.isPreparingInitialContent
            )
        }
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
        if showsCharacterAlbumsSkeleton {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(0..<characterAlbumsSkeletonCount, id: \.self) { _ in
                    LoadingSkeleton(cornerRadius: 16)
                        .frame(height: 180)
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(characterAlbumsGridInsets)
            .transition(.opacity)
        } else if store.characters.isEmpty {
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
                            ],
                            preloadedImage: preloadedThumbnail(
                                for: character
                            )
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
            .listRowInsets(characterAlbumsGridInsets)
            .transition(.opacity)
        }
    }

    private var showsCharacterAlbumsSkeleton: Bool {
        if store.characters.isEmpty {
            return store.isPreparingInitialContent
        }
        return hydratedCharacterThumbnailRequests
            != initialCharacterThumbnailRequests
    }

    private var characterAlbumsTransitionAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.25)
    }

    private var characterAlbumsSkeletonCount: Int {
        guard !store.characters.isEmpty else {
            return Self.initialThumbnailCount
        }
        return min(store.characters.count, Self.initialThumbnailCount)
    }

    private var characterAlbumsGridInsets: EdgeInsets {
        EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
    }

    private var characterThumbnailRequests: [CharacterAlbumThumbnailRequest] {
        store.characters.compactMap { character in
            let representativeHead = store.headsByID[
                character.representativeHeadID
            ]
            return CharacterAlbumThumbnailRequest(
                character: character,
                representativeHead: representativeHead
            )
        }
    }

    private var initialCharacterThumbnailRequests:
        [CharacterAlbumThumbnailRequest] {
        store.characters.prefix(Self.initialThumbnailCount).compactMap {
            character in
            CharacterAlbumThumbnailRequest(
                character: character,
                representativeHead: store.headsByID[
                    character.representativeHeadID
                ]
            )
        }
    }

    private func preloadedThumbnail(
        for character: CharacterRecord
    ) -> UIImage? {
        guard let request = CharacterAlbumThumbnailRequest(
            character: character,
            representativeHead: store.headsByID[
                character.representativeHeadID
            ]
        ) else {
            return nil
        }
        return hydratedCharacterThumbnails[request]
    }

    private var characterThumbnailPreheatTaskID:
        CharacterAlbumThumbnailPreheatTaskID {
        CharacterAlbumThumbnailPreheatTaskID(
            initialRequests: initialCharacterThumbnailRequests,
            validRequests: characterThumbnailRequests,
            removesObsoleteFiles: !store.isPreparingInitialContent
        )
    }

    private var reviewNavigationItems: [ReviewNavigationItem] {
        var items: [ReviewNavigationItem] = []
        let unresolvedCount = store.unresolvedClusters.count

        if unresolvedCount > 0 {
            items.append(
                ReviewNavigationItem(
                    id: .unresolved,
                    title: "검토 필요",
                    systemImage:
                        "person.crop.circle.badge.questionmark",
                    count: unresolvedCount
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
    private func resetCharacterData() async {
        await store.resetCharacterData()
    }

    @MainActor
    private func resetAlbums() async {
        await store.resetCharacterAlbums()
    }
}

private struct CharacterAlbumThumbnailPreheatTaskID: Hashable {
    let initialRequests: [CharacterAlbumThumbnailRequest]
    let validRequests: [CharacterAlbumThumbnailRequest]
    let removesObsoleteFiles: Bool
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
