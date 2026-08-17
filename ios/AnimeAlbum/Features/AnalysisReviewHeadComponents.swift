import SwiftUI
import UIKit

struct CharacterResultStrip: View {
    let heads: [HeadDetection]
    let photos: any PhotoThumbnailProviding
    @Binding var browserScrollTargetID: UUID?
    let onOpen: (HeadDetection, UIImage?) -> Void
    let onChange: (HeadDetection) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(heads) { head in
                    ReviewHeadThumbnail(
                        photos: photos,
                        head: head,
                        onOpen: { image in onOpen(head, image) },
                        onChange: { onChange(head) }
                    )
                    .id(head.id)
                }
            }
            .scrollTargetLayout()
        }
        .analysisStatusHorizontalScrollViewport()
        .scrollPosition(id: $browserScrollTargetID, anchor: .center)
    }
}

struct ReviewHeadThumbnail: View {
    let photos: any PhotoThumbnailProviding
    let head: HeadDetection
    var count: Int?
    let onOpen: (UIImage?) -> Void
    let onChange: () -> Void
    @State private var transitionImage: UIImage?
    @State private var thumbnailImage: UIImage?

    init(
        photos: any PhotoThumbnailProviding,
        head: HeadDetection,
        count: Int? = nil,
        onOpen: @escaping (UIImage?) -> Void,
        onChange: @escaping () -> Void
    ) {
        self.photos = photos
        self.head = head
        self.count = count
        self.onOpen = onOpen
        self.onChange = onChange
    }

    var body: some View {
        CroppedHeadThumbnailView(
            photos: photos,
            head: head,
            onSourceImageLoaded: { transitionImage = $0 },
            onCroppedImageLoaded: { thumbnailImage = $0 }
        )
            .frame(width: 104, height: 104)
            .overlay {
                PhotoBrowserThumbnailSource(
                    id: head.id,
                    image: thumbnailImage,
                    cornerRadius: 16
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomTrailing) {
                if let count {
                    countOverlay(count)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .gesture(
                LongPressGesture(minimumDuration: 0.5, maximumDistance: 10)
                    .exclusively(before: TapGesture())
                    .onEnded { value in
                        switch value {
                        case .first(true):
                            onChange()
                        case .second:
                            onOpen(transitionImage)
                        default:
                            break
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("캐릭터 사진")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen(transitionImage) }
            .accessibilityAction(named: "캐릭터 변경") { onChange() }
    }

    private func countOverlay(_ count: Int) -> some View {
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )

            Text(count, format: .number)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(
                    minWidth: 0,
                    maxWidth: .infinity,
                    minHeight: 0,
                    maxHeight: .infinity,
                    alignment: .bottomTrailing
                )
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
                .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
        }
        .frame(height: 72)
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct AnalysisAssetGrid: View {
    enum ThumbnailStyle: Equatable {
        case fullPhoto
        case croppedHead
    }

    let photos: any PhotoThumbnailProviding
    let assets: [CharacterAlbumAsset]
    let thumbnailStyle: ThumbnailStyle
    let width: CGFloat
    let displayScale: CGFloat
    @Binding var browserScrollTargetID: UUID?
    let itemAccessibilityLabel: String
    let onOpen: (CharacterAlbumAsset, UIImage?) -> Void
    var onChangeCharacter: ((CharacterAlbumAsset) -> Void)? = nil

    private let gridSpacing: CGFloat = 2
    private let gridGeometry = FixedColumnPhotoGridGeometry(
        columnCount: 3,
        spacing: 2
    )

    var body: some View {
        ScrollView {
            LazyVGrid(columns: gridGeometry.columns, spacing: gridSpacing) {
                ForEach(assets) { asset in
                    photoButton(for: asset)
                        .id(asset.sourceHeadID)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, gridSpacing)
        }
        .scrollPosition(id: $browserScrollTargetID, anchor: .center)
        .preheatPhotoThumbnails(targets: preheatTargets, photos: photos)
    }

    @ViewBuilder
    private func photoButton(for asset: CharacterAlbumAsset) -> some View {
        if let onChangeCharacter {
            photoButtonContent(for: asset)
                .contextMenu {
                    Button {
                        onChangeCharacter(asset)
                    } label: {
                        Label("캐릭터 변경", systemImage: "folder")
                    }
                }
                .accessibilityAction(named: "캐릭터 변경") {
                    onChangeCharacter(asset)
                }
        } else {
            photoButtonContent(for: asset)
        }
    }

    private func photoButtonContent(
        for asset: CharacterAlbumAsset
    ) -> some View {
        Group {
            switch thumbnailStyle {
            case .fullPhoto:
                SquarePhotoTransitionButton(
                    photos: photos,
                    assetIdentifier: asset.assetIdentifier,
                    sourceID: asset.sourceHeadID,
                    accessibilityLabel: itemAccessibilityLabel
                ) { image in
                    onOpen(asset, image)
                }
            case .croppedHead:
                AnalysisCroppedHeadTransitionButton(
                    photos: photos,
                    head: asset.sourceHead,
                    accessibilityLabel: itemAccessibilityLabel
                ) { image in
                    onOpen(asset, image)
                }
            }
        }
    }

    private var preheatTargets: [PhotoThumbnailPreheatTarget<String>] {
        assets.compactMap { asset in
            PhotoThumbnailPreheatTarget.square(
                id: asset.id,
                assetIdentifier: asset.assetIdentifier,
                crop: thumbnailStyle == .croppedHead
                    ? asset.sourceHead.box
                    : nil,
                geometry: gridGeometry,
                containerWidth: width,
                displayScale: displayScale
            )
        }
    }
}

private struct AnalysisCroppedHeadTransitionButton: View {
    let photos: any PhotoThumbnailProviding
    let head: HeadDetection
    let accessibilityLabel: String
    let onOpen: (UIImage?) -> Void
    @State private var sourceImage: UIImage?

    var body: some View {
        Button {
            onOpen(sourceImage)
        } label: {
            SquareCroppedHeadThumbnailView(
                photos: photos,
                head: head,
                transitionSourceID: head.id,
                onSourceImageLoaded: { sourceImage = $0 }
            )
        }
        .buttonStyle(NoAnimationSelectionButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

struct AnalysisUnresolvedGridView: View {
    let store: AppStore
    let groups: [UnresolvedReviewGroup]

    private var clusters: [ClusterResult] {
        groups.compactMap { group in
            guard var cluster = store.unresolvedClusters.first(where: {
                $0.id == group.clusterID
            }) else {
                return nil
            }
            cluster.headIDs = group.members.map(\.id)
            cluster.representativeHeadID = group.representative.id
            return cluster
        }
    }

    var body: some View {
        UnresolvedClusterGrid(clusters: clusters) { cluster in
            if let group = groups.first(where: {
                $0.clusterID == cluster.id
            }) {
                NavigationLink {
                    AnalysisUnresolvedClusterDetailView(
                        store: store,
                        request: UnresolvedClusterDetailRequest(
                            clusterID: group.clusterID,
                            heads: group.members,
                            assignmentHeadIDs: group.assignmentHeadIDs
                        )
                    )
                } label: {
                    UnresolvedClusterTile(store: store, cluster: cluster)
                        .clipShape(
                            RoundedRectangle(
                                cornerRadius: 16,
                                style: .continuous
                            )
                        )
                        .contentShape(
                            RoundedRectangle(
                                cornerRadius: 16,
                                style: .continuous
                            )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("검토 필요 캐릭터 그룹 열기")
            }
        }
        .navigationTitle("검토 필요")
        .navigationBarTitleDisplayMode(.large)
    }
}

struct AnalysisCharacterGridView: View {
    let store: AppStore
    let group: CharacterReviewGroup
    @Environment(\.displayScale) private var displayScale
    @State private var assignmentRequest: CharacterAssignmentRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var browserScrollTargetID: UUID?

    private var currentCharacter: CharacterRecord {
        store.characters.first(where: { $0.id == group.character.id })
            ?? group.character
    }

    private var heads: [HeadDetection] {
        group.heads.compactMap { snapshotHead in
            guard let head = store.headsByID[snapshotHead.id],
                  head.characterID == group.character.id else {
                return nil
            }
            return head
        }
    }

    private var currentGroup: CharacterReviewGroup {
        CharacterReviewGroup(
            character: currentCharacter,
            heads: heads
        )
    }

    private var assets: [CharacterAlbumAsset] {
        CharacterAlbumAsset.groupedPreservingOrder(from: heads)
    }

    var body: some View {
        GeometryReader { proxy in
            AnalysisAssetGrid(
                photos: store.photos,
                assets: assets,
                thumbnailStyle: .croppedHead,
                width: proxy.size.width,
                displayScale: displayScale,
                browserScrollTargetID: $browserScrollTargetID,
                itemAccessibilityLabel: "캐릭터 사진 보기",
                onOpen: open,
                onChangeCharacter: changeCharacter
            )
        }
        .navigationTitle(currentCharacter.label)
        .navigationBarTitleDisplayMode(.inline)
        .photoBrowser(
            photos: store.photos,
            request: $photoBrowserRequest,
            onReanalyze: reanalyzeAsset,
            onDelete: deletePhotoBrowserItem
        ) { headIDs, onAssigned in
            CharacterAssignmentSheet(
                store: store,
                request: CharacterAssignmentRequest(
                    headIDs: headIDs,
                    purpose: .changeCharacter
                ),
                onAssigned: onAssigned
            )
        }
        .sheet(item: $assignmentRequest) { request in
            CharacterAssignmentSheet(store: store, request: request)
        }
    }

    private func open(_ asset: CharacterAlbumAsset, image: UIImage?) {
        let items = AnalysisStatusPhotoBrowserItems.make(
            group: currentGroup,
            initialHeadID: asset.sourceHeadID
        )
        photoBrowserRequest = PhotoBrowserRequest(
            items: items,
            initialItemID: asset.sourceHeadID,
            initialImage: image,
            assetActionConfiguration: .characterAlbum,
            onCurrentItemChange: { browserScrollTargetID = $0 }
        )
    }

    private func changeCharacter(_ asset: CharacterAlbumAsset) {
        assignmentRequest = CharacterAssignmentRequest(
            headIDs: Set(asset.heads.map(\.id)),
            purpose: .changeCharacter
        )
    }

    private func reanalyzeAsset(_ assetIdentifier: String) {
        Task {
            await store.reanalyzeAsset(assetIdentifier)
        }
    }

    private func deletePhotoBrowserItem(
        _ item: PhotoBrowserItem,
        action: PhotoBrowserDeletionAction
    ) async -> Bool {
        switch action {
        case .removeFromAlbum:
            return await store.reassignHeads(
                item.actionIDs,
                to: nil
            ).didChange
        case .removeFromReview:
            assertionFailure("분류 완료 화면에서는 검토 목록 제거를 지원하지 않습니다.")
            return false
        case .deleteFromPhotoLibrary:
            return await store.deleteCharacterAssets([
                item.assetIdentifier,
            ])
        }
    }
}
