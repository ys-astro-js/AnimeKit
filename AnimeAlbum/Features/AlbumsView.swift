import PhotosUI
import SwiftUI

struct AlbumsView: View {
    @ObservedObject var store: AppStore
    @State private var selectedItems: [PhotosPickerItem] = []
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !store.unresolvedHeads.isEmpty {
                        NavigationLink {
                            UnresolvedView(store: store)
                        } label: {
                            UnresolvedBannerView(
                                count: store.unresolvedClusters.isEmpty
                                    ? nil
                                    : store.unresolvedClusters.count,
                                isLoading: store.isClusteringUnresolved
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }

                    if !store.syncResults.isEmpty
                        || (store.isSyncing && store.syncProgress.currentAssetIdentifier != nil) {
                        SyncResultCarouselView(store: store)
                    }

                    if store.characters.isEmpty {
                        ContentUnavailableView("아직 앨범이 없습니다", systemImage: "photo.stack")
                            .padding(.top, 80)
                    } else {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(store.characters) { character in
                                NavigationLink {
                                    CharacterDetailView(store: store, character: character)
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if let head = store.heads.first(where: { $0.id == character.representativeHeadID }) {
                                            DetectedHeadThumbnailView(photos: store.photos, head: head)
                                                .frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 16))
                                        } else {
                                            PhotoThumbnailView(photos: store.photos, assetIdentifier: character.representativeAssetIdentifier)
                                                .frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 16))
                                        }
                                        Text(character.label).font(.headline).lineLimit(1)
                                        Text("이미지 \(Set(store.heads.filter { $0.characterID == character.id }.map(\.assetIdentifier)).count)개")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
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
            .navigationTitle("캐릭터 앨범")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(
                        selection: $selectedItems,
                        maxSelectionCount: AppConstants.maximumInitialAssets,
                        selectionBehavior: .default,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label("사진 추가", systemImage: "photo.badge.plus")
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
    }
}

private struct UnresolvedBannerView: View {
    let count: Int?
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.title2)
                .foregroundStyle(.orange)
            if let count {
                Text("미등록 캐릭터 \(count)명")
                    .font(.headline)
            } else {
                Text("미등록 캐릭터")
                    .font(.headline)
            }
            Spacer()
            if isLoading {
                ProgressView()
            } else {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(.orange.opacity(0.35), lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

private struct SyncResultCarouselView: View {
    @ObservedObject var store: AppStore
    @State private var visibleAssetIdentifier: String?

    private var currentAssetIdentifier: String? {
        store.isSyncing ? store.syncProgress.currentAssetIdentifier : nil
    }

    private var results: [LiveAssetClassificationResult] {
        var results = store.syncResults
        if let currentAssetIdentifier,
           !results.contains(where: { $0.assetIdentifier == currentAssetIdentifier }) {
            results.append(
                LiveAssetClassificationResult(
                    assetIdentifier: currentAssetIdentifier,
                    heads: store.currentSyncHeads,
                    classifications: store.currentSyncClassifications
                )
            )
        }
        return results
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if store.isSyncing {
                    ProgressView()
                } else {
                    Image(systemName: "checkmark.circle.fill")
                }
                Text(store.isSyncing ? "분류 중" : "분류 결과")
            }
                .font(.headline)
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(results) { result in
                        SyncResultCard(
                            photos: store.photos,
                            result: result,
                            isLive: result.assetIdentifier == currentAssetIdentifier,
                            progress: store.syncProgress
                        )
                            .containerRelativeFrame(
                                .horizontal,
                                count: 1,
                                span: 1,
                                spacing: 12
                            )
                            .id(result.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
            .scrollPosition(id: $visibleAssetIdentifier)
        }
        .onAppear {
            visibleAssetIdentifier = currentAssetIdentifier ?? results.last?.id
        }
        .onChange(of: currentAssetIdentifier) { _, assetIdentifier in
            guard let assetIdentifier else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                visibleAssetIdentifier = assetIdentifier
            }
        }
    }
}

private struct SyncResultCard: View {
    let photos: any PhotoLibraryService
    let result: LiveAssetClassificationResult
    let isLive: Bool
    let progress: AnalysisProgress

    var body: some View {
        AnalysisPreviewView(
            photos: photos,
            assetIdentifier: result.assetIdentifier,
            heads: result.heads,
            classifications: result.classifications,
            analysisProgress: isLive ? progress : nil
        )
        .frame(height: 210)
    }
}

private struct CharacterAlbumAsset: Identifiable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
}

private struct CharacterDetailView: View {
    @ObservedObject var store: AppStore
    let character: CharacterRecord
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 4)]

    private var memberAssets: [CharacterAlbumAsset] {
        var assetOrder: [String] = []
        var headsByAsset: [String: [HeadDetection]] = [:]

        for head in store.heads where head.characterID == character.id {
            if headsByAsset[head.assetIdentifier] == nil {
                assetOrder.append(head.assetIdentifier)
            }
            headsByAsset[head.assetIdentifier, default: []].append(head)
        }

        return assetOrder.compactMap { assetIdentifier in
            guard let heads = headsByAsset[assetIdentifier] else { return nil }
            return CharacterAlbumAsset(
                assetIdentifier: assetIdentifier,
                heads: heads
            )
        }
    }

    var body: some View {
        ScrollView {
            if memberAssets.isEmpty {
                ContentUnavailableView(
                    "앨범이 비어 있습니다",
                    systemImage: "photo.stack"
                )
                .padding(.top, 80)
            } else {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(memberAssets) { asset in
                        NavigationLink {
                            CharacterImageDetailView(
                                store: store,
                                character: character,
                                asset: asset
                            )
                        } label: {
                            SquarePhotoThumbnailView(
                                photos: store.photos,
                                assetIdentifier: asset.assetIdentifier
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(character.label) 사진 보기")
                    }
                }
                .padding(4)
            }
        }
        .navigationTitle(character.label)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SquarePhotoThumbnailView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String

    var body: some View {
        GeometryReader { proxy in
            PhotoThumbnailView(
                photos: photos,
                assetIdentifier: assetIdentifier
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

private struct CharacterImageDetailView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let character: CharacterRecord
    let asset: CharacterAlbumAsset

    var body: some View {
        AnalysisPreviewView(
            photos: store.photos,
            assetIdentifier: asset.assetIdentifier,
            heads: asset.heads
        )
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle(character.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("미등록으로 이동") {
                    reassign(to: nil)
                }
                ForEach(store.characters.filter { $0.id != character.id }) { target in
                    Button(target.label) {
                        reassign(to: target.id)
                    }
                }
            } label: {
                Label("재분류", systemImage: "arrow.triangle.2.circlepath")
            }
        }
    }

    private func reassign(to characterID: UInt64?) {
        Task {
            for head in asset.heads {
                await store.reassignHead(head.id, to: characterID)
            }
            dismiss()
        }
    }
}

struct PhotoThumbnailView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { ProgressView() }
        }
        .clipped()
        .task(id: assetIdentifier) { image = await photos.thumbnail(for: assetIdentifier, size: CGSize(width: 500, height: 500)) }
    }
}

struct CroppedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    @State private var image: UIImage?
    @State private var isLoading = true

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if isLoading {
                ProgressView()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .clipped()
        .task(id: head.id) {
            image = nil
            isLoading = true
            guard let source = await photos.thumbnail(
                for: head.assetIdentifier,
                size: CGSize(width: 900, height: 900)
            ), !Task.isCancelled else {
                isLoading = false
                return
            }
            let box = head.box
            let croppedImage = await Task.detached(priority: .userInitiated) {
                autoreleasepool {
                    try? ImageTensorFactory.croppedImage(
                        image: source,
                        normalizedBox: box
                    )
                }
            }.value
            guard !Task.isCancelled else { return }
            image = croppedImage
            isLoading = false
        }
        .accessibilityLabel("캐릭터 크롭")
    }
}

struct DetectedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.black)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                    let boxRect = ImageGeometry.displayedRect(
                        for: head.box,
                        imageSize: image.size,
                        containerSize: proxy.size
                    )
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: proxy.size))
                        path.addRect(boxRect)
                    }
                    .fill(.black.opacity(0.48), style: FillStyle(eoFill: true))
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(.yellow, lineWidth: 3)
                        .frame(width: boxRect.width, height: boxRect.height)
                        .position(x: boxRect.midX, y: boxRect.midY)
                        .shadow(color: .black.opacity(0.8), radius: 1)
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
        .clipped()
        .task(id: head.id) {
            image = await photos.thumbnail(for: head.assetIdentifier, size: CGSize(width: 700, height: 700))
        }
        .accessibilityLabel("감지된 캐릭터")
    }

}
