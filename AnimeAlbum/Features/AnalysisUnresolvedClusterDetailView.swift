import SwiftUI
import UIKit

struct AnalysisUnresolvedClusterDetailView: View {
    let store: AppStore
    let request: UnresolvedClusterDetailRequest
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

    private var viewerHeads: [HeadDetection] {
        memberAssets.compactMap(\.heads.first)
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: gridSpacing) {
                ForEach(memberAssets) { asset in
                    if let initialHeadID = asset.heads.first?.id {
                        SquarePhotoTransitionButton(
                            photos: store.photos,
                            assetIdentifier: asset.assetIdentifier,
                            sourceID: initialHeadID,
                            accessibilityLabel: "검토 필요 사진 보기"
                        ) { image in
                            photoBrowserRequest = PhotoBrowserRequest(
                                heads: viewerHeads,
                                initialHeadID: initialHeadID,
                                initialImage: image,
                                title: { _ in "검토 필요" },
                                actionIDs: { _ in request.assignmentHeadIDs }
                            )
                        }
                    }
                }
            }
            .padding(.vertical, gridSpacing)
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
}
