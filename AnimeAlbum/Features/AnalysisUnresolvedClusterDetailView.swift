import SwiftUI
import UIKit

struct AnalysisUnresolvedClusterDetailView: View {
    let store: AppStore
    let request: UnresolvedClusterDetailRequest
    @Environment(\.displayScale) private var displayScale
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: CharacterAssignmentRequest?
    private let gridSpacing: CGFloat = 2
    private let photoGridGeometry = FixedColumnPhotoGridGeometry(
        columnCount: 3,
        spacing: 2
    )

    private var clusterHeads: [HeadDetection] {
        request.heads.map { store.headsByID[$0.id] ?? $0 }
    }

    private var memberAssets: [CharacterAlbumAsset] {
        CharacterAlbumAsset.groupedPreservingOrder(from: clusterHeads)
    }

    var body: some View {
        GeometryReader { proxy in
            let assets = memberAssets
            let viewerHeads = assets.compactMap(\.heads.first)
            let preheatTargets = photoGridPreheatTargets(
                assets: assets,
                width: proxy.size.width,
                displayScale: displayScale
            )
            ScrollView {
                LazyVGrid(
                    columns: photoGridGeometry.columns,
                    spacing: gridSpacing
                ) {
                    ForEach(assets) { asset in
                        SquarePhotoTransitionButton(
                            photos: store.photos,
                            assetIdentifier: asset.assetIdentifier,
                            sourceID: asset.sourceHeadID,
                            accessibilityLabel: "검토 필요 사진 보기"
                        ) { image in
                            photoBrowserRequest = PhotoBrowserRequest(
                                heads: viewerHeads,
                                initialHeadID: asset.sourceHeadID,
                                initialImage: image,
                                title: { _ in "검토 필요" },
                                actionIDs: { _ in request.assignmentHeadIDs }
                            )
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, gridSpacing)
            }
            .preheatPhotoThumbnails(
                targets: preheatTargets,
                photos: store.photos
            )
        }
        .navigationTitle("검토 필요")
        .navigationBarTitleDisplayMode(.inline)
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                assignmentRequest = CharacterAssignmentRequest(
                    headIDs: headIDs,
                    purpose: .changeCharacter
                )
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            CharacterAssignmentSheet(store: store, request: request)
        }
    }

    private func photoGridPreheatTargets(
        assets: [CharacterAlbumAsset],
        width: CGFloat,
        displayScale: CGFloat
    ) -> [PhotoThumbnailPreheatTarget<String>] {
        return assets.compactMap { asset in
            PhotoThumbnailPreheatTarget.square(
                id: asset.id,
                assetIdentifier: asset.assetIdentifier,
                geometry: photoGridGeometry,
                containerWidth: width,
                displayScale: displayScale
            )
        }
    }
}
