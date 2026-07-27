import SwiftUI
import UIKit

struct AnalysisUnresolvedClusterDetailView: View {
    let store: AppStore
    let request: UnresolvedClusterDetailRequest
    @Environment(\.displayScale) private var displayScale
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: HeadAssignmentRequest?
    private let gridSpacing: CGFloat = 2

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: gridSpacing),
            count: 3
        )
    }

    private var clusterHeads: [HeadDetection] {
        request.heads.map { store.headsByID[$0.id] ?? $0 }
    }

    private var memberAssets: [CharacterAlbumAsset] {
        var assetOrder: [String] = []
        var headsByAsset: [String: [HeadDetection]] = [:]

        for head in clusterHeads {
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
        GeometryReader { proxy in
            let assets = memberAssets
            let viewerHeads = assets.compactMap(\.heads.first)
            let preheatTargets = photoGridPreheatTargets(
                assets: assets,
                width: proxy.size.width,
                displayScale: displayScale
            )
            ScrollView {
                LazyVGrid(columns: columns, spacing: gridSpacing) {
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
                assignmentRequest = HeadAssignmentRequest(headIDs: headIDs)
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            HeadAssignmentSheet(store: store, request: request)
        }
    }

    private func photoGridPreheatTargets(
        assets: [CharacterAlbumAsset],
        width: CGFloat,
        displayScale: CGFloat
    ) -> [PhotoThumbnailPreheatTarget<String>] {
        let itemWidth = max((width - gridSpacing * 2) / 3, 1)
        return assets.compactMap { asset in
            PhotoThumbnailRequest(
                assetIdentifier: asset.assetIdentifier,
                viewSize: CGSize(width: itemWidth, height: itemWidth),
                displayScale: displayScale
            ).map {
                PhotoThumbnailPreheatTarget(
                    id: asset.id,
                    request: $0.cacheRequest
                )
            }
        }
    }
}
