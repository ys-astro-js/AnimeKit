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
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if store.isSyncing || !store.syncResults.isEmpty {
                    AnalysisStatusFloatingBar(store: store)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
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

private struct AnalysisStatusFloatingBar: View {
    @ObservedObject var store: AppStore

    private var completedCount: Int {
        store.syncProgress.processed
            + store.syncProgress.skipped
            + store.syncProgress.failed
    }

    private var progressText: String {
        guard store.syncProgress.total > 0 else { return "준비 중" }
        return "\(completedCount)/\(store.syncProgress.total)"
    }

    var body: some View {
        NavigationLink {
            AnalysisStatusView(store: store)
        } label: {
            floatingBarLabel
        }
        .buttonStyle(.plain)
        .accessibilityLabel("사진 정리 현황")
        .accessibilityValue(progressText)
    }

    @ViewBuilder
    private var floatingBarLabel: some View {
        let content = HStack(spacing: 12) {
            CircularAnalysisProgressView(progress: store.syncProgress)

            Text(store.isSyncing ? "사진 정리 중" : "사진 정리 완료")
                .font(.headline)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(progressText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)

            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .contentShape(Capsule())

        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.background, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

private struct CircularAnalysisProgressView: View {
    let progress: AnalysisProgress

    private var fraction: Double {
        min(max(progress.fraction, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.secondary.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.25), value: fraction)
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

private struct AnalysisStatusView: View {
    @ObservedObject var store: AppStore

    private var completedCount: Int {
        store.syncProgress.processed
            + store.syncProgress.skipped
            + store.syncProgress.failed
    }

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
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                statusSummary

                if results.isEmpty {
                    ContentUnavailableView(
                        store.isSyncing ? "사진 준비 중" : "검토할 사진 없음",
                        systemImage: store.isSyncing ? "photo.badge.clock" : "checkmark.circle"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("검토")
                            .font(.title2.bold())

                        LazyVStack(spacing: 16) {
                            ForEach(results.indices, id: \.self) { index in
                                let result = results[index]
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("사진 \(index + 1)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.secondary)

                                    AnalysisPreviewView(
                                        photos: store.photos,
                                        assetIdentifier: result.assetIdentifier,
                                        heads: result.heads,
                                        classifications: result.classifications
                                    )
                                    .frame(height: 240)
                                    .clipShape(RoundedRectangle(cornerRadius: 20))
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("사진 정리")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statusSummary: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(store.isSyncing ? "정리 중" : "정리 완료")
                    .font(.title2.bold())
                Spacer()
                if store.syncProgress.total > 0 {
                    Text("\(completedCount)/\(store.syncProgress.total)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            ProgressView(value: store.syncProgress.fraction)
                .tint(.accentColor)

            HStack(spacing: 20) {
                StatusCount(title: "완료", value: store.syncProgress.processed)
                StatusCount(title: "건너뜀", value: store.syncProgress.skipped)
                StatusCount(title: "실패", value: store.syncProgress.failed)
            }
        }
        .padding(18)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct StatusCount: View {
    let title: String
    let value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value, format: .number)
                .font(.headline.monospacedDigit())
        }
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
